# Power BI Report Guide — most & least bought products by branch

Builds the same four graphs as the web dashboard section
“Product preference by branch” (`index.html`), but **generated in Power BI
Desktop** from the warehouse datasets. Power BI Desktop is already installed
on this machine (Microsoft Store app); no database connection is required if
you use the CSV route below.

| Graph | Power BI visual | Page |
|---|---|---|
| Most-bought products, units (Top 5 per branch) | Clustered bar chart | Product Preference |
| Top 5 share of branch units vs All other products | Donut chart | Product Preference |
| Least-bought products, units (Bottom 5 per branch) | Clustered bar chart | Product Preference |
| Category revenue share in branch | Donut chart | Product Preference |
| Monthly revenue trend + branch headlines (bonus) | Line chart + table + cards | Branch Overview |

## 1. Import the data (CSV route — recommended)

Datasets are in `powerbi/data/` (exported from `sql/12_powerbi_datasets.sql`;
see `powerbi/data/README.md` to regenerate them).

1. Open **Power BI Desktop** → **Get Data → Text/CSV** → select
   `branch_product_performance.csv` → **Load**. Repeat for
   `branch_category_share.csv`, `monthly_branch_sales.csv`, `branch_summary.csv`.
2. **Transform data** (Power Query) and rename the tables (right-click query →
   Rename) exactly as the DAX in `powerbi/measures.dax` expects:
   `branch_product`, `branch_category`, `monthly_branch_sales`, `branch_summary`.
3. Check types on `branch_product`: `net_quantity`, `sales_lines`,
   `qty_rank_in_branch` = Whole number; money/share columns = Decimal.
   ⚠️ The `is_top5_by_units` / `is_bottom5_by_units` columns arrive as text
   `t`/`f` from the CSV export — either leave them (all measures/visual
   filters in this guide use the numeric `qty_rank_in_branch` instead) or
   Replace Values `t→TRUE`, `f→FALSE` and set type **Logical**.
4. On `monthly_branch_sales`, set `month_date` type to **Date**.
5. **Close & Apply.**

### Alternative: import straight from PostgreSQL / Neon
**Get Data → PostgreSQL database** → Server = the host part of your Neon
*direct* connection string (e.g. `ep-xxxx.region.aws.neon.tech`), Database =
`hardware_dw` → **Import** (not DirectQuery) → tick `dw.vw_powerbi_branch_product`,
`dw.vw_powerbi_branch_category`, `dw.vw_powerbi_monthly_branch`,
`dw.vw_powerbi_branch_summary` → Load, then rename tables as above.
(Import mode embeds a snapshot in the .pbix, so the published report keeps
working without DB credentials. You need Node/Postgres only to have loaded
the warehouse first — see `docs/VERCEL_DEPLOYMENT.md` Step 2.)

## 2. Add the calculated column and measures

- Select table `branch_product` → **Modeling → New column** → paste:
  ```
  Top5 or Other =
  IF ( branch_product[qty_rank_in_branch] <= 5,
       branch_product[product_name], "All other products" )
  ```
- **Modeling → New measure** → paste each measure from `powerbi/measures.dax`
  (`Total Units Sold`, `Total Revenue Inc VAT`, `Top 5 Units`, `Least 5 Units`,
  `Top 5 Share of Branch Units %`, `Product Share of Branch Units %`,
  `Product Units Rank`, `Category Revenue`, `Category Revenue Share %`,
  `Monthly Revenue`). Set formats: units `#,##0`, shares `0.00%`.

## 3. Page 1 — “Product Preference by Branch”

Add a page named **Product Preference by Branch**, then:

1. **Branch slicer:** Slicer visual → `branch_name` (from `branch_product`)
   → Format → single-select. This one slicer redraws every visual below.
2. **Most-bought bar graph:** Clustered bar chart → Axis `product_name`,
   Values `Total Units Sold`. Visual filter (Filters pane, on this visual):
   `qty_rank_in_branch` **Less than or equal to 5**. Sort descending:
   visual `…` → Sort axis → `Total Units Sold` (descending). Title:
   “Most bought products — units (Top 5)”.
3. **Top-5-vs-rest pie:** Donut chart → Legend `Top5 or Other`,
   Values `Total Units Sold`. Gives the Top 5 products as slices plus one
   “All other products” slice. Title: “Top 5 share of branch units”.
   Add card visual with `Top 5 Share of Branch Units %` beside it.
4. **Least-bought bar graph:** Clustered bar chart → Axis `product_name`,
   Values `Total Units Sold`. Visual filter: `qty_rank_in_branch`
   **Greater than or equal to 44** (48 products/branch ⇒ ranks 44–48 are the
   bottom 5). Sort ascending by `Total Units Sold`. Title:
   “Least bought products — units (Bottom 5)”.
5. **Category pie:** Donut chart (data from `branch_category`) → Legend
   `category`, Values `Category Revenue`. Title:
   “Category revenue share in branch”.
6. **Comparison table:** Table visual → `product_name`, `category`,
   `Total Units Sold`, `Product Share of Branch Units %`,
   `Total Revenue Inc VAT`, `Product Units Rank`; visual filters as in (2),
   sort by `Total Units Sold` descending. Optional: select `Total Units Sold`
   → Format → Cell elements → Data bars.

## 4a. Trend comparison visuals (years × branches)

On the **Branch Overview** page (or the Product Preference page):

1. **Yearly lines per branch:** Line chart → Axis `calendar_year`,
   Legend `branch_name`, Values `Yearly Revenue` (from
   `monthly_branch_sales`). All six branches share one axis — the
   comparison the web dashboard draws from `yearlyBranchTrend`.
2. **Branch share pie:** Donut chart → Legend `branch_name`,
   Values `sales_inc_tax` (from `branch_summary`).
3. **Year share pie:** Donut chart → Legend `calendar_year`,
   Values `Yearly Revenue` (from `monthly_branch_sales`).
4. **Monthly lines per branch:** Line chart → Axis `month_date`,
   Legend `branch_name`, Values `Monthly Revenue`, with a slicer on
   `calendar_year` (2025 by default) — mirrors `monthlyBranchCompare`.
5. **Year × branch pivot:** Matrix visual → Rows `branch_name`,
   Columns `calendar_year`, Values `Yearly Revenue`
   (Format → Cell elements → Background color for a heatmap effect).

6. **More yearly lines (transactions / profit / units):** duplicate the
   yearly line chart and swap Values to `Monthly Transactions` /
   `Monthly Profit` (measures in `powerbi/measures.dax`); for units, sum
   `net_quantity` from `monthly_branch_sales` (add a `Monthly Units`
   measure the same way). Axis/Legend stay `calendar_year` × `branch_name`.
7. **Category yearly lines:** the monthly table has no category, so import
   the fact-based query once — Get Data → PostgreSQL database → **SQL
   statement** (paste the `categoryYearlyTrend` query from
   `docs/API.md` / `api/olap.js`), Load — then Line chart: Axis
   `calendar_year`, Legend `category`, Values `revenue_inc_tax`.

8. **Peak/slow product monthly lines:** import the `productMonthlySales`
   SQL statement (Get Data → PostgreSQL → SQL statement, `year`/`branch`
   literals edited as needed) → two Line charts (Axis `month_name`,
   Legend `product_name`, Values `net_quantity`) filtered by
   `product_group` = top / bottom. Findings & recommendations:
   `docs/RECOMMENDATIONS.md`.
9. **Branch contributions ranked:** Bar chart / table from
   `branch_summary` sorted descending by `sales_inc_tax`
   (BR001 Mbarara 27.32% → BR006 Isingiro 10.11% of 10-year revenue).

Verified pattern in this data: every branch grows strongly — 2025 revenue
is ×8–×11 its 2016 level (BR001 Mbarara UGX 134M → 1,461M, +51.4% in 2025
alone; BR003 Sheema +50.4% in 2025) — and BR001 stays the largest branch
in every year, with the same branch order (BR001 > BR002 > … > BR006)
throughout 2016–2025.

## 4. Page 2 — “Branch Overview” (optional)

- Line chart: Axis `month_date` (`monthly_branch_sales`), Values
  `Monthly Revenue`, Legend `branch_name`.
- Table from `branch_summary`: branch, transactions, revenue, margin %,
  revenue share %, rank. Cards for `Total Units Sold` / `Total Revenue Inc VAT`
  using the measures (they respect the branch slicer).

## 5. Save / publish

**File → Save As** → `hardware-data-warehouse.pbix` (the imported data travels
inside the file; the CSV/Postgres source is only needed to **Refresh** after
the warehouse is rebuilt). Optional: **Home → Publish** to the Power BI
Service with a free Microsoft 365/Power BI account.

## What the data actually shows (verified from the loaded warehouse)

Demand per product is fairly diffuse — favourites differ by branch and the
Top 5 is only ~12% of units everywhere — while category preference is consistent:

| Branch | Most bought (units) | Least bought (units) | Top-5 share of units |
|---|---|---|---|
| BR001 Mbarara | Tape Measure 5m (1,907) | Hand Saw (1,392) | 11.93% |
| BR002 Ntungamo | Ceramic Wash Basin (1,393) | Nails 4 inch 1kg (968) | 11.82% |
| BR003 Sheema | Cement 50kg Bag (1,109) | Concrete Admixture 1L (693) | 12.21% |
| BR004 Kabale | Paint Roller Set (970) | Copper Cable 2.5mm2 x 100m (618) | 12.45% |
| BR005 Ibanda | Dust Mask Pack of 10 (860) | Cement 50kg Bag (473) | 12.48% |
| BR006 Isingiro | Claw Hammer 16oz (742) | Emulsion Paint White 20L (414) | 12.52% |

Category revenue leader in **every** branch: **Plumbing & Sanitation**
(e.g. BR001 UGX 1,229,909,040 = 20.88% of branch revenue), followed by
Garden & Outdoor. “Least bought” = bottom 5 by units among products sold at
least once in that branch (all 48 products sold in every branch — 288 rows —
so no zero-sale products are hidden).
