SET search_path TO gold


-- Change number of customers over time 
SELECT 
	EXTRACT(YEAR FROM order_date) as YEAR, -- or use DATE_PART()
	-- DATE_PART('YEAR',order_date) as YEAR2, 
	EXTRACT(MONTH FROM order_date) as Month, -- or use DATE_PART()
	TO_CHAR(order_date,'Month') month_name,
	COUNT(DISTINCT customer_key) as total_customers,
	SUM(quantity) as total_quantity,
	SUM(sales_amount) as total_sales
FROM fact_sales
WHERE order_date IS NOT NULL
GROUP BY YEAR,Month,month_name
ORDER BY YEAR,Month,month_name

-- Change number of customers over time 
SELECT 
	-- DATE_TRUNC('month',order_date),
	TO_CHAR(order_date,'yyyy-Mon'),
	COUNT(DISTINCT customer_key) as total_customers,
	SUM(quantity) as total_quantity,
	SUM(sales_amount) as total_sales
FROM fact_sales
WHERE order_date IS NOT NULL
GROUP BY 1
ORDER BY MIN(order_date);
-- cumulative analysis

SELECT 
	order_date,
	total_sales,
	SUM(total_sales) OVER(
	ORDER BY order_date) AS running_total_sales,
	-- Defualt frame is between unbouned preceding and current row,
	AVG(avg_price) OVER(
	ORDER BY order_date
	ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
	) AS moving_average_price
FROM 
(SELECT 
	 DATE_TRUNC('year',order_date)::date AS order_date,
	SUM(sales_amount) AS total_sales ,
	AVG(price) as avg_price
FROM fact_sales
WHERE order_date IS NOT NULL
GROUP BY  DATE_TRUNC('year',order_date)
ORDER BY  DATE_TRUNC('year',order_date))

-- Performance Analysis
-- analyze the yearly performance of products by comparing 
-- each product sales to both it's average sales performanc and 
-- the previous year sales
WITH yearly_product_sales AS(
SELECT 
	EXTRACT( YEAR FROM f.order_date) AS order_year,
	p.product_name,
	SUM(f.sales_amount) AS current_sales
FROM fact_sales as f
LEFT JOIN dim_products as p
USING(product_key)
WHERE f.order_date  IS NOT NULL
GROUP BY order_year,p.product_name
ORDER BY order_year
)

SELECT 
	order_year,
	product_name,
	current_sales,
	ROUND(AVG(current_sales) OVER (PARTITION BY product_name),2) AS average_sales_per_product,
    ROUND(current_sales-AVG(current_sales) OVER (PARTITION BY product_name),2)  AS diff_avg,
	CASE WHEN current_sales-AVG(current_sales) OVER (PARTITION BY product_name)>0 THEN 'Above Average'
	     WHEN current_sales-AVG(current_sales) OVER (PARTITION BY product_name)<0 THEN 'Below Average'
		 END AS average_change,
   -- year over year analysis and can apply ( month over month )
   LAG(current_sales) OVER(PARTITION BY product_name ORDER BY order_year) as previous_sales,
   current_sales -LAG(current_sales) OVER(PARTITION BY product_name ORDER BY order_year) AS diff_per_year,
   	CASE WHEN current_sales-LAG(current_sales) OVER(PARTITION BY product_name ORDER BY order_year) >0 THEN 'Increase'
	     WHEN current_sales-LAG(current_sales) OVER(PARTITION BY product_name ORDER BY order_year) <0 THEN 'Decrease'
		 ELSE 'No Change'
		 END AS Year_change

   
FROM yearly_product_sales
ORDER BY product_name,order_year


-- part to whole analysis

WITH category_sales AS (SELECT 
	category,
	SUM(sales_amount) as total_sales
	
FROM fact_sales AS f
LEFT JOIN dim_products AS p
USING(product_key)
GROUP BY category)
SELECT 
	category,
	total_sales,
	SUM(total_sales) OVER() overall_sales,
	CONCAT(ROUND((total_sales/SUM(total_sales) OVER())*100,2),'%' )AS percentage_of_total
FROM category_sales


-- Data Segmentation
-- segment products into cost ranges and count how many products
-- fall into each segment
WITH prodcut_segment AS(SELECT 
	product_key,
	product_name,
	cost,
	CASE WHEN cost <100 THEN 'Below 100'
		 WHEN cost BETWEEN 100 AND 500 THEN '100-500'
		 WHEN cost BETWEEN 500 AND 1000 THEN '500-1000'
		 ELSE 'Above 1000'
		 END AS cost_range
FROM dim_products
)
SELECT 
	cost_range,
	COUNT(product_key)
FROM prodcut_segment
GROUP BY cost_range

 -- Group customers into three segments based on their spending behavior
WITH customer_spending AS(
SELECT 
 	 c.customer_key,
	 SUM(f.sales_amount) AS total_spending,
	 MIN (f.order_date) first_order_date,
	 MAX(f.order_date) last_order_date,
	-- ROUND(((MAX(f.order_date)-MIN (f.order_date))/365.)*12.,0),
	(EXTRACT (YEAR FROM MAX(f.order_date))- EXTRACT(YEAR FROM MIN(f.order_date)))*12+
	(EXTRACT (MONTH FROM MAX(f.order_date))-EXTRACT(MONTH FROM MIN(f.order_date))) AS life_span
	 
FROM fact_sales AS f
LEFT JOIN dim_customers AS c
USING (customer_key)

GROUP BY c.customer_key
)
SELECT 

	CASE WHEN life_span>=12 AND total_spending >5000 THEN 'VIP'
		 WHEN life_span>=12 AND total_spending <5000 THEN 'REGULAR'
		 ELSE 'NEW'
		 END AS customer_segment,
	COUNT(customer_key) AS total_customers
FROM customer_spending
GROUP BY 1
ORDER BY total_customers DESC 

-- REPORTING
set search_path to gold

WITH customer_base_query AS (
SELECT 
	f.order_number,
	f.product_key,
	f.order_date,
	f.sales_amount,
	f.quantity,
	c.customer_key,
	c.customer_number,
	c.first_name ||' '|| c.last_name as customer_name,
	c.birthdate ,
	EXTRACT(YEAR FROM AGE(CURRENT_DATE, c.birthdate)) AS age

FROM fact_sales  AS f
LEFT JOIN dim_customers AS c
USING (customer_key)
WHERE order_date IS NOT NULL)



,customer_aggregation AS (SELECT 
	customer_key,
	customer_number,
	customer_name,
	age,
	COUNT(DISTINCT order_number) as total_orders,
	SUM(sales_amount) as total_sales,
	SUM(quantity) as total_quantity,
	COUNT(DISTINCT product_key ) as total_products,
	MAX(order_date) AS last_order_date,
	(EXTRACT (YEAR FROM MAX(order_date))- EXTRACT(YEAR FROM MIN(order_date)))*12+
	(EXTRACT (MONTH FROM MAX(order_date))-EXTRACT(MONTH FROM MIN(order_date))) AS life_span
	
FROM  customer_base_query
GROUP BY 1,2,3,4
)
SELECT
	customer_key,
	customer_number,
	customer_name,
	age,
	CASE WHEN age <20 THEN 'under 20'
		 WHEN age between 20 and 29 THEN '20-29'
		 WHEN age between 30 and 39 THEN '30-39'
		 WHEN age between 40 and 49 THEN '40-49'
	 	ELSE '50 and above'	
	END AS age_group,
	CASE WHEN life_span >= 12 AND total_sales > 5000 THEN 'VIP'
    	 WHEN life_span >= 12 AND total_sales <= 5000 THEN 'Regular'
		 ELSE 'New'
	END  as customer_segment,
	last_order_date,
	EXTRACT(YEAR FROM AGE(CURRENT_DATE, last_order_date)) * 12
	+ EXTRACT(MONTH FROM AGE(CURRENT_DATE, last_order_date)) AS recency,
	total_orders,
	total_sales,
	total_quantity,
	total_products
	life_span,
	CASE WHEN total_sales =0 then 0
		 ELSE total_sales/total_orders
		 END AS average_order_sales,
	CASE WHEN life_span =0 then 0
		 ELSE total_sales/life_span
		 END AS average_monthly_spend

	
FROM customer_aggregation

set search_path to gold

WITH products_base_query AS(SELECT 
	f.order_number,
	f.order_date,
	f.customer_key,
	f.sales_amount,
	f.quantity,
	p.product_key,
	p.product_name,
	p.category,
	p.subcategory,
	p.cost
	
FROM fact_sales as f
LEFT JOIN dim_products as p
USING (product_key)
WHERE order_date IS NOT NULL)
,
product_aggregation AS(
SELECT
	product_key,
	product_name,
	category,
	subcategory,
	cost,
	(EXTRACT (YEAR FROM MAX(order_date))- EXTRACT(YEAR FROM MIN(order_date)))*12+
	(EXTRACT (MONTH FROM MAX(order_date))-EXTRACT(MONTH FROM MIN(order_date))) AS life_span,
	MAX(order_date) AS last_order_date,
	SUM(sales_amount) AS total_sales ,
	SUM(quantity) total_quantity,
	COUNT(DISTINCT order_number) AS  total_orders,
	COUNT(DISTINCT customer_key) AS total_customers,
	ROUND(SUM(sales_amount:: NUMERIC )/NULLIF(SUM(quantity),0),1) AS average_price
	
FROM products_base_query
GROUP BY 1,2,3,4,5
)

SELECT 
	product_key,
	product_name,
	category,
	subcategory,
	cost,
	last_order_date,
	EXTRACT(YEAR FROM AGE(CURRENT_DATE, last_order_date)) * 12
	+ EXTRACT(MONTH FROM AGE(CURRENT_DATE, last_order_date)) AS recency,	
	life_span,
	total_orders,
	total_customers,
	total_sales,
	total_quantity,
	average_price,
	CASE WHEN total_sales>50000 THEN 'High Performance'
		 WHEN total_sales>10000 THEN 'Mid Range'
		 ELSE 'Low Performance'
	END AS procut_segmentation,
	CASE WHEN total_orders =0 THEN 0
	 	 ELSE  total_sales/total_orders 
	END AS average_order_revenue,
	CASE WHEN life_span=0 THEN 0
		 ELSE total_sales/life_span
	END AS average_monthly_revenue
FROM product_aggregation



SELECT *
FROM information_schema.tables

WHERE table_name ='dim_customers'




-- Create Customer Analytics View
CREATE VIEW Customer_Report AS
WITH customer_base_query AS (
    SELECT 
        f.order_number,
        f.product_key,
        f.order_date,
        f.sales_amount,
        f.quantity,
        c.customer_key,
        c.customer_number,
        c.first_name ||' '|| c.last_name as customer_name,
        c.birthdate,
        EXTRACT(YEAR FROM AGE(CURRENT_DATE, c.birthdate)) AS age
    FROM fact_sales AS f
    LEFT JOIN dim_customers AS c
    USING (customer_key)
    WHERE order_date IS NOT NULL
),
customer_aggregation AS (
    SELECT 
        customer_key,
        customer_number,
        customer_name,
        age,
        COUNT(DISTINCT order_number) as total_orders,
        SUM(sales_amount) as total_sales,
        SUM(quantity) as total_quantity,
        COUNT(DISTINCT product_key) as total_products,
        MAX(order_date) AS last_order_date,
        (EXTRACT(YEAR FROM MAX(order_date))- EXTRACT(YEAR FROM MIN(order_date)))*12+
        (EXTRACT(MONTH FROM MAX(order_date))-EXTRACT(MONTH FROM MIN(order_date))) AS life_span
    FROM customer_base_query
    GROUP BY 1,2,3,4
)
SELECT
    customer_key,
    customer_number,
    customer_name,
    age,
    CASE WHEN age <20 THEN 'under 20'
         WHEN age between 20 and 29 THEN '20-29'
         WHEN age between 30 and 39 THEN '30-39'
         WHEN age between 40 and 49 THEN '40-49'
         ELSE '50 and above'	
    END AS age_group,
    CASE WHEN life_span >= 12 AND total_sales > 5000 THEN 'VIP'
         WHEN life_span >= 12 AND total_sales <= 5000 THEN 'Regular'
         ELSE 'New'
    END as customer_segment,
    last_order_date,
    EXTRACT(YEAR FROM AGE(CURRENT_DATE, last_order_date)) * 12
    + EXTRACT(MONTH FROM AGE(CURRENT_DATE, last_order_date)) AS recency,
    total_orders,
    total_sales,
    total_quantity,
    total_products,
    life_span,
    CASE WHEN total_sales = 0 THEN 0
         ELSE total_sales/total_orders
    END AS average_order_sales,
    CASE WHEN life_span = 0 THEN 0
         ELSE total_sales/life_span
    END AS average_monthly_spend
FROM customer_aggregation;

















CREATE VIEW Products_Report AS
WITH products_base_query AS (
    SELECT 
        f.order_number,
        f.order_date,
        f.customer_key,
        f.sales_amount,
        f.quantity,
        p.product_key,
        p.product_name,
        p.category,
        p.subcategory,
        p.cost
    FROM fact_sales as f
    LEFT JOIN dim_products as p
    USING (product_key)
    WHERE order_date IS NOT NULL
),
product_aggregation AS (
    SELECT
        product_key,
        product_name,
        category,
        subcategory,
        cost,
        (EXTRACT(YEAR FROM MAX(order_date))- EXTRACT(YEAR FROM MIN(order_date)))*12+
        (EXTRACT(MONTH FROM MAX(order_date))-EXTRACT(MONTH FROM MIN(order_date))) AS life_span,
        MAX(order_date) AS last_order_date,
        SUM(sales_amount) AS total_sales,
        SUM(quantity) total_quantity,
        COUNT(DISTINCT order_number) AS total_orders,
        COUNT(DISTINCT customer_key) AS total_customers,
        ROUND(SUM(sales_amount::NUMERIC)/NULLIF(SUM(quantity),0),1) AS average_price
    FROM products_base_query
    GROUP BY 1,2,3,4,5
)
SELECT 
    product_key,
    product_name,
    category,
    subcategory,
    cost,
    last_order_date,
    EXTRACT(YEAR FROM AGE(CURRENT_DATE, last_order_date)) * 12
    + EXTRACT(MONTH FROM AGE(CURRENT_DATE, last_order_date)) AS recency,	
    life_span,
    total_orders,
    total_customers,
    total_sales,
    total_quantity,
    average_price,
    CASE WHEN total_sales > 50000 THEN 'High Performance'
         WHEN total_sales > 10000 THEN 'Mid Range'
         ELSE 'Low Performance'
    END AS product_segmentation,
    CASE WHEN total_orders = 0 THEN 0
         ELSE total_sales/total_orders 
    END AS average_order_revenue,
    CASE WHEN life_span = 0 THEN 0
         ELSE total_sales/life_span
    END AS average_monthly_revenue
FROM product_aggregation;







select min(order_date),max(order_date)
from fact_sales























