# Power BI Desktop reproduction

This folder is a report build guide, not a native .pbix file. Open Power BI Desktop, then **Home → Get data → Text/CSV**.

Load `outputs/monthly_region.csv` as Orders, and `outputs/category_monthly_region.csv` as Categories.
- Use Power Query to convert month strings into month-start dates, e.g. `Date.FromText([month] & "-01")`. Rename new column MonthStart.
- Create shared Month and Region dimensions from distinct Orders month and region values, and use one-to-many relationships to Orders and Categories. Both tables are aggregate facts; never join them directly.
- Configure all relationship filter directions from dimensions toward facts.
- In Model view create these measures in Orders:

```dax
Delivered Orders = SUM(Orders[delivered_orders])
Merchandise GMV = SUM(Orders[gmv])
Average Order Value = DIVIDE([Merchandise GMV], [Delivered Orders])
Known SLA = SUM(Orders[known_sla])
Late Orders = SUM(Orders[late_orders])
Late Rate = DIVIDE([Late Orders], [Known SLA])
On Time Rate = IF([Known SLA] > 0, 1 - [Late Rate], BLANK())
Average Delivery Days = DIVIDE(SUM(Orders[delivery_days_sum]), SUM(Orders[known_delivery]))
Category GMV = SUM(Categories[gmv])
Category Items = SUM(Categories[items])
```

Construct the report:
1. Date slicer from Month, state slicer from Region.
2. Four cards: Merchandise GMV, Delivered Orders, Average Order Value, On Time Rate.
3. Clustered column chart: Month / Merchandise GMV.
4. Bar chart: Region / Late Rate; visual-level filter Known SLA >= 100.
5. Bar chart: Categories[category] / Category GMV; Top N 8 by Category GMV.
6. Table: Region, Delivered Orders, Merchandise GMV, Late Rate, Average Delivery Days.
7. Separate page for monthly trends and source/methodology.

Default period all months and states. Check totals against README (GMV R$13,221,498.11 and 96,478 delivered orders). Slicer selections must apply to both fact tables; categories are item-grain aggregates, not order counts. Format percentages as 2 decimals and BRL currency.

Do not add profitability, refund or ROAS metrics unless source data supporting those calculations is available.
