"""Reproduce analyses from original Olist CSVs; do not redistribute raw records."""
from pathlib import Path
import sqlite3,json,hashlib,gzip,base64
import pandas as pd
ROOT=Path(__file__).resolve().parent
RAW=ROOT/'raw'; OUT=ROOT/'outputs'
OUT.mkdir(exist_ok=True)
mapping={
'orders':'olist_orders_dataset.csv','customers':'olist_customers_dataset.csv',
'order_items':'olist_order_items_dataset.csv','payments':'olist_order_payments_dataset.csv',
'products':'olist_products_dataset.csv','translations':'product_category_name_translation.csv'}
with sqlite3.connect(':memory:') as c:
    source={}
    for table,name in mapping.items():
        f=RAW/name
        frame=pd.read_csv(f)
        source[table]={'rows':len(frame),'sha256':hashlib.sha256(f.read_bytes()).hexdigest()}
        frame.to_sql(table,c,index=False)
        if table in ('orders','order_items','payments'):c.execute(f'CREATE INDEX ix_{table}_order ON {table}(order_id)')
        if table=='customers':c.execute('CREATE UNIQUE INDEX ix_customer ON customers(customer_id)')
    c.executescript((ROOT/'sql/analysis.sql').read_text())
    queries={
 'monthly_region':'SELECT * FROM monthly_region ORDER BY month,region',
 'category_monthly_region':'SELECT * FROM category_monthly_region ORDER BY month,region,category',
 'monthly_performance':'SELECT * FROM monthly_performance ORDER BY month',
 'region_performance':'SELECT * FROM region_performance ORDER BY gmv DESC',
 'category_performance':'SELECT * FROM category_performance ORDER BY gmv DESC',
    }
    data={}
    for n,q in queries.items():
        t=pd.read_sql_query(q,c)
        t.to_csv(OUT/f'{n}.csv',index=False)
        data[n]=json.loads(t.to_json(orient='records'))
    kpi=dict(zip(['delivered_orders','gmv','freight','paid_amount','known_sla','late_orders','known_delivery','delivery_days_sum'],
      c.execute('SELECT SUM(delivered_orders),SUM(gmv),SUM(freight),SUM(paid_amount),SUM(known_sla),SUM(late_orders),SUM(known_delivery),SUM(delivery_days_sum) FROM monthly_region').fetchone()))
    totals=c.execute("SELECT COUNT(*),COUNT(DISTINCT order_id) FROM delivered_order_fact").fetchone()
    assert totals[0]==totals[1]==kpi['delivered_orders']
    delivered=c.execute("SELECT COUNT(*) FROM orders WHERE order_status='delivered'").fetchone()[0]
    assert delivered==totals[0]
    independent=c.execute("SELECT SUM(i.price) FROM order_items i JOIN orders o USING(order_id) WHERE o.order_status='delivered'").fetchone()[0]
    assert abs(independent-kpi['gmv'])<.01
    category=c.execute("SELECT SUM(gmv) FROM category_performance").fetchone()[0]
    assert abs(category-kpi['gmv'])<.01
    assert kpi['late_orders']<=kpi['known_sla']<=kpi['delivered_orders']
    status=pd.read_sql_query('SELECT order_status,COUNT(*) AS orders FROM orders GROUP BY order_status',c)
    status.to_csv(OUT/'order_status.csv',index=False)
    kpi['total_orders']=int(status.orders.sum())
    kpi['avg_order_value']=kpi['gmv']/kpi['delivered_orders']
    kpi['late_rate']=kpi['late_orders']/kpi['known_sla']
    kpi['avg_delivery_days']=kpi['delivery_days_sum']/kpi['known_delivery']
    data['order_status']=json.loads(status.to_json(orient='records'))
    data['kpi']=kpi;data['source']=source
    data['checks']=['Unique order grain','Matches delivered order source count','GMV matches independent item-grain sum','Category GMV reconciles to order GMV','SLA numerator <= known SLA denominator']
(OUT/'analysis.json').write_text(json.dumps(data,indent=2,allow_nan=False))
packed={}
for name in ('monthly_region','category_monthly_region'):
    rs=data[name]; cols=list(rs[0]); packed[name]={'columns':cols,'rows':[[r.get(k) for k in cols] for r in rs]}
encoded=base64.b64encode(gzip.compress(json.dumps(packed,separators=(',',':'),allow_nan=False).encode(),mtime=0)).decode()
(ROOT/'dashboard/data.js').write_text("window.OLIST_GZIP='"+encoded+"';\n")
print(json.dumps(kpi,indent=2))
print('Data reconciliation: PASS')
