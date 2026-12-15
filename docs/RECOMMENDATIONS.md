# Recommendations — seasonal peaks, slow sellers & branch contributions

Evidence from the loaded warehouse (10 years, 2016–2025; verified locally and
in Neon). The dashboard section “Seasonal peaks, slow sellers & branch
contributions” (`productMonthlySales` action) draws the monthly lines behind
§1–§2 and generates the same recommendations from the live data; §3 is drawn
from `branchSummary`. Note: demand here is simulated (deterministic seed), so
treat peaks as *observed patterns to confirm with real POS data*, not fixed
calendar seasonality.

## 1. Products that record much sales in certain months

All-years product × calendar-month peaks (units summed over 10 years):

| Product | Peak month (all years) | Units |
|---|---|---|
| Safety Helmet | January | 672 |
| Garden Spade | October | 670 |
| Waterproof Sealant 5L | July | 664 |
| LED Bulb 9W | December | 660 |
| Wood Screws Box 500 piece | May | 657 |

In a single recent year the peaks are sharp but move around — e.g. all-branch
2025: Paint Roller Set 206 units in June vs 23 in August; Building Sand
170 in October vs 50 in February; Cement 50kg Bag 157 in November.

**Recommendations**
1. **Pre-position stock before observed peak months** for the products above
   (reorders/promotions should land *before* January/June/October/November
   peaks, not after).
2. **Hold safety stock for volatile products** (e.g. Paint Roller Set swung
   23→206 units/month in 2025): order on a min/max basis, not a fixed monthly
   quantity.
3. **Re-check peaks each year in Power BI** (month slicer on
   `monthly_branch_sales` + the `productMonthlySales` SQL statement import):
   a peak that repeats 2–3 years running is real seasonality; a one-off spike
   is noise to ignore.

## 2. Products in each branch that are not normally sold (slow sellers)

Bottom products per branch in 2025 still sell in 10–12 months of the year,
but at low, sporadic volumes — and some months are net-negative (returns
exceed sales, e.g. BR006 Cement 50kg Bag −22 units in its worst month).
“Not normally sold” therefore means *consistently lowest*, not zero:

| Branch | Slowest products (2025 units) |
|---|---|
| BR001 Mbarara | Wood Screws Box 500 piece (192), Claw Hammer 16oz (202), Dust Mask Pack of 10 (215) |
| BR002 Ntungamo | Work Gloves Pair (112), Water Pump 0.5 HP (113), Electric Lawn Mower (134) |
| BR003 Sheema | Roofing Sheet 32g x 3m (109), Concrete Admixture 1L (120), Emulsion Paint White 20L (128) |
| BR004 Kabale | Copper Cable 2.5mm2 x 100m (80), Paint Brush Set 6 piece (84), Wheelbarrow (106) |
| BR005 Ibanda | Tower Bolt 8 inch (72), Wheelbarrow (84), Gloss Paint Blue 4L (86) |
| BR006 Isingiro | Ceramic Wash Basin (49), Shower Head Set (52), LED Bulb 9W (63) |

**Recommendations**
4. **Do not delist on one year’s data alone** — first fix display/pricing and
   run a promotion/bundle test with a top seller (e.g. Wheelbarrow appears in
   three branches’ bottom lists — a range/price problem worth one test, not
   three silent delistings).
5. **Reorder slower lines smaller and less often** in BR004–BR006, where even
   mid-range products sell in low double digits per month; keep shelf depth
   for the branch’s Top 5 instead.
6. **Investigate return-heavy months** (negative net units) before reordering:
   check quality/fit/description problems on those SKUs first.

## 3. Branch contributions to the business — highest to lowest

10-year totals from `dw.vw_branch_performance_summary` (revenue inc. VAT):

| Rank | Branch | Revenue (UGX) | Share % | Cumulative % | Profit (UGX) | Margin % | Transactions |
|---|---|---|---|---|---|---|---|
| 1 | BR001 Mbarara Branch | 5,891,731,293 | 27.32 | 27.32 | 2,021,337,783 | 40.5 | 12,516 |
| 2 | BR002 Ntungamo Branch | 4,466,334,008 | 20.71 | 48.03 | 1,528,081,594 | 40.4 | 9,274 |
| 3 | BR003 Sheema Branch | 3,363,580,929 | 15.60 | 63.63 | 1,151,918,378 | 40.4 | 7,161 |
| 4 | BR004 Kabale Branch | 3,031,752,417 | 14.06 | 77.69 | 1,042,321,413 | 40.6 | 6,168 |
| 5 | BR005 Ibanda Branch | 2,630,168,422 | 12.20 | 89.89 | 906,876,313 | 40.7 | 5,356 |
| 6 | BR006 Isingiro Branch | 2,180,119,018 | 10.11 | 100.00 | 746,807,106 | 40.4 | 4,525 |

(Margins are near-identical ≈40.4–40.7% — the ranking is driven by volume,
not by one branch being much more profitable per sale.)

**Recommendations**
7. **Protect BR001–BR002 first**: together 48.03% of revenue. Deepest stock,
   best staff cover and first call on fast-moving lines there; any stockout
   there costs roughly 3× the same stockout in BR006.
8. **80% payout point is BR004 (rank 4, cumulative 77.69%) → BR005 crosses
   80%**: availability fixes and promotions in BR001–BR005 return fastest;
   sequence improvement work in that order.
9. **Grow BR005–BR006 by copying proven lines, not by adding range**: stock
   the Top-5 products that sell in BR001–BR002 (see §1 lines by branch
   selector), and apply the slow-seller tests in §2 before widening their
   catalogues. Their gap is volume (≈4,500–5,400 transactions vs 12,516),
   so footfall/conversion — not margin — is the lever.
