-- Olist E-Commerce: order-grain analytics
-- All monetary values BRL; merchandise GMV excludes freight and fees.
CREATE VIEW delivered_order_fact AS
WITH item AS (
 SELECT order_id, COUNT(*) AS units, SUM(price) AS gmv, SUM(freight_value) AS freight
 FROM order_items GROUP BY order_id
), payment AS (
 SELECT order_id, SUM(payment_value) AS paid_amount
 FROM payments GROUP BY order_id
)
SELECT o.order_id, c.customer_state AS region, substr(o.order_purchase_timestamp,1,7) AS month,
       o.order_purchase_timestamp AS purchased_at, o.order_delivered_customer_date AS delivered_at,
       o.order_estimated_delivery_date AS promised_at, i.units, i.gmv, i.freight,
       p.paid_amount,
       CASE WHEN o.order_purchase_timestamp IS NOT NULL AND o.order_delivered_customer_date IS NOT NULL
           AND julianday(o.order_delivered_customer_date)>=julianday(o.order_purchase_timestamp)
           THEN julianday(o.order_delivered_customer_date)-julianday(o.order_purchase_timestamp) END AS delivery_days,
       CASE WHEN o.order_delivered_customer_date IS NOT NULL AND o.order_estimated_delivery_date IS NOT NULL
           AND julianday(o.order_delivered_customer_date)>=julianday(o.order_purchase_timestamp)
           THEN CASE WHEN date(o.order_delivered_customer_date)>date(o.order_estimated_delivery_date) THEN 1 ELSE 0 END END AS late
FROM orders o JOIN customers c USING(customer_id)
LEFT JOIN item i USING(order_id) LEFT JOIN payment p USING(order_id)
WHERE o.order_status='delivered';

CREATE VIEW category_fact AS
SELECT o.order_id,substr(o.order_purchase_timestamp,1,7) AS month,c.customer_state AS region,
       COALESCE(t.product_category_name_english,p.product_category_name,'unknown') AS category,
       i.price AS gmv,i.freight_value AS freight
FROM order_items i JOIN orders o USING(order_id) JOIN customers c USING(customer_id)
LEFT JOIN products p USING(product_id) LEFT JOIN translations t USING(product_category_name)
WHERE o.order_status='delivered';

CREATE VIEW monthly_region AS
SELECT month,region, COUNT(*) AS delivered_orders, COALESCE(SUM(gmv),0) AS gmv,
       COALESCE(SUM(freight),0) AS freight, COALESCE(SUM(paid_amount),0) AS paid_amount,
       SUM(CASE WHEN late IS NOT NULL THEN 1 ELSE 0 END) AS known_sla,
       COALESCE(SUM(late),0) AS late_orders, COUNT(delivery_days) AS known_delivery,
       COALESCE(SUM(delivery_days),0) AS delivery_days_sum, COALESCE(SUM(units),0) AS items
FROM delivered_order_fact GROUP BY month,region;

CREATE VIEW category_monthly_region AS
SELECT month,region,category, COUNT(*) AS items, SUM(gmv) AS gmv, SUM(freight) AS freight
FROM category_fact GROUP BY month,region,category;

-- Report 1: delivered-order monthly GMV, revenue changes, service-level performance.
CREATE VIEW monthly_performance AS
WITH m AS (
 SELECT month, SUM(delivered_orders) delivered_orders, SUM(gmv) gmv,
 SUM(gmv)/NULLIF(SUM(delivered_orders),0) avg_order_value,
 SUM(late_orders)*1.0/NULLIF(SUM(known_sla),0) late_rate,
 SUM(delivery_days_sum)/NULLIF(SUM(known_delivery),0) avg_delivery_days
 FROM monthly_region GROUP BY month
)
SELECT *, (gmv-LAG(gmv) OVER(ORDER BY month))/NULLIF(LAG(gmv) OVER(ORDER BY month),0) AS mom_gmv_growth
FROM m;

-- Report 2: regional performance with enough deliveries for comparison.
CREATE VIEW region_performance AS
SELECT region,SUM(delivered_orders) delivered_orders,SUM(gmv) gmv,
 SUM(gmv)/NULLIF(SUM(delivered_orders),0) avg_order_value,
 SUM(late_orders)*1.0/NULLIF(SUM(known_sla),0) late_rate,
 SUM(delivery_days_sum)/NULLIF(SUM(known_delivery),0) avg_delivery_days
FROM monthly_region GROUP BY region;

-- Report 3: category merchandise GMV. Separate line-item grain avoids multiplying orders.
CREATE VIEW category_performance AS
SELECT category,SUM(items) items,SUM(gmv) gmv,SUM(freight) freight
FROM category_monthly_region GROUP BY category;
