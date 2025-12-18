use project;

CREATE TABLE stg_customers (
  customer_id INT,
  first_name VARCHAR(100),
  last_name VARCHAR(100),
  phone_number VARCHAR(255),
  city VARCHAR(100),
  updated_at DATETIME2,
  loaded_file_name VARCHAR(255),
  LoadedDateTime DATETIME2 
);

CREATE TABLE stg_products (
  product_id INT ,
  name VARCHAR(255),
  category VARCHAR(100),
  price INT,	
  Updatedat DATETIME2,
  load_file_name VARCHAR(255),
  LoadedDateTime DATETIME2 
);

CREATE TABLE stg_sales (
  sale_id BIGINT,
  product_id INT,
  customer_id INT,
  qty INT,
  Price INT,
  Total_amt BIGINT,
  sale_date DATE,
  load_file_name VARCHAR(255),
  LoadedDateTime DATETIME2 
);

SELECT * FROM stg_customers;
TRUNCATE TABLE stg_customers;
SELECT * FROM stg_products;
TRUNCATE TABLE stg_products;
SELECT * FROM stg_sales;
TRUNCATE TABLE stg_sales;
select * from inventory_daily;

CREATE TABLE inventory_daily (
  inventory_date DATE,
  product_id INT,
  boh INT,  -- beginning on hand
  eoh INT  -- ending on hand
);
select * from inventory_daily;

 CREATE TABLE etl_audit (
  audit_id INT IDENTITY(1,1) PRIMARY KEY,
  package_name VARCHAR(200),
  run_start DATETIME,
  run_end DATETIME,
  status VARCHAR(50),
  error_message VARCHAR(MAX)
);
select * from etl_audit;


CREATE TABLE fact_sales (
  product_sk INT IDENTITY(1,1) PRIMARY KEY,
  sale_id BIGINT ,
  product_id INT,
  customer_id INT,
  qty INT,
  Price INT,
  Total_amt BIGINT,
  sale_date DATE,
  LoadedDateTime DATETIME2
);



CREATE TABLE dim_product (
  product_sk INT IDENTITY(1,1) PRIMARY KEY,
  product_id INT ,
  name VARCHAR(255),
  category VARCHAR(100),
  price INT,	
  total_qty_sold BIGINT,
  is_active BIT,
  start_date DATETIME,
  end_date DATETIME NULL,
  LastUpdatedDateTime DATETIME2
);
SELECT * FROM fact_sales;
TRUNCATE TABLE fact_sales;

CREATE TABLE dim_customer (
  customer_sk INT IDENTITY(1,1) PRIMARY KEY,
  customer_id INT ,
  first_name VARCHAR(100),
  last_name VARCHAR(100),
  phone_number VARCHAR(255),
  city VARCHAR(100),
  total_amt_spent BIGINT,
  is_active BIT,
  start_date DATETIME,
  end_date DATETIME NULL,
  LastUpdatedDateTime DATETIME2
);
select * from dim_customer;

select * from dim_product;
delete from dim_customer;
delete from dim_product;

select * from etl_audit;

CREATE PROCEDURE insert_dim_product
AS 
BEGIN

MERGE INTO dim_product as target
USING
(SELECT product_id, name, category, price, Updatedat, LoadedDateTime FROM stg_products) as source
ON (target.product_id=source.product_id AND target.is_active=1)
WHEN MATCHED AND (target.name<>source.name OR target.category<>source.category OR target.price<>source.price) THEN
	UPDATE SET is_active=0, 
				start_date=Updatedat,
				end_date=GETDATE(),
				LastUpdatedDateTime=GETDATE()
WHEN NOT MATCHED THEN
	INSERT (product_id, name, category, price, is_active, start_date, end_date, LastUpdatedDateTime) VALUES
			(source.product_id, source.name, source.category, source.price,1, source.Updatedat, NULL, GETDATE())
WHEN NOT MATCHED BY SOURCE THEN
	UPDATE SET is_active=0, 
				end_date=GETDATE(),
				LastUpdatedDateTime=GETDATE();
INSERT INTO DIM_PRODUCT (product_id, name, category, price, is_active, start_date, end_date, LastUpdatedDateTime)
SELECT s.product_id, s.name, s.category, s.price, 1, s.Updatedat, NULL, GETDATE()
FROM stg_products as s
LEFT JOIN dim_product as t
ON (s.product_id=t.product_id AND s.name=t.name AND s.category=t.category AND s.price=t.price AND is_active=1)
where t.product_id is NULL;

END;
 

CREATE PROCEDURE insert_dim_customer
AS 
BEGIN
MERGE INTO dim_customer AS d
USING stg_customers AS s
    ON d.customer_id = s.customer_id
   AND d.is_active = 1   
WHEN MATCHED
     AND (
            d.first_name <> s.first_name
         OR d.last_name  <> s.last_name
         OR d.phone_number <> s.phone_number
         OR d.city       <> s.city
         )
THEN
    UPDATE SET
        d.is_active = 0,
        d.end_date  = GETDATE(),
		d.LastUpdatedDateTime = GETDATE()

WHEN NOT MATCHED BY TARGET
THEN
    INSERT (
        customer_id,
        first_name,
        last_name,
        phone_number,
        city,
        total_amt_spent,
        is_active,
        start_date,
        end_date,
        LastUpdatedDateTime
    )
    VALUES (
        s.customer_id,
        s.first_name,
        s.last_name,
        s.phone_number,
        s.city,
        NULL,         
        1,
        GETDATE(),
        NULL,
        GETDATE()
    )
 
WHEN NOT MATCHED BY SOURCE
THEN
    UPDATE SET
        d.is_active = 0,
        d.end_date  = GETDATE()
;
 
INSERT INTO dim_customer (
    customer_id,
    first_name,
    last_name,
    phone_number,
    city,
    total_amt_spent,
    is_active,
    start_date,
    end_date,
    LastUpdatedDateTime
)
SELECT 
    stg.customer_id,
    stg.first_name,
    stg.last_name,
    stg.phone_number,
    stg.city,
    NULL,
    1,
    GETDATE(),
    NULL,
    GETDATE()
FROM stg_customers stg
LEFT JOIN dim_customer d
    ON d.customer_id = stg.customer_id
   AND d.first_name  = stg.first_name
   AND d.last_name   = stg.last_name
   AND d.phone_number     = stg.phone_number
   AND d.city        = stg.city
   AND d.is_active   = 1
WHERE d.customer_id IS NULL;
END;



CREATE PROCEDURE LOAD_INVENTORY
		@LastestRunDate DATE
AS
BEGIN
	WITH sold_qty AS(
		SELECT p.product_id, sale_date , sum(qty) as total_qantity_sold

		FROM dim_product as p

		left join stg_sales as s

		on p.product_id=s.product_id 

		WHERE sale_date> @LastestRunDate AND is_active=1 

		GROUP BY p.product_id, sale_date

		),

		boh_data as(

		SELECT ISNULL(a.sale_date,DATEADD(day,+1,b.inventory_date)) as sale_date, a.product_id,

		ISNULL(b.eoh,0) as latest_boh, isNUll(a.total_qantity_sold,0) as total_qantity_sold

		FROM sold_qty a

		LEFT JOIN inventory_daily b

		ON a.product_id=b.product_id AND 

			b.inventory_date= DATEADD(day,-1,a.sale_date)

		),

		final_cte as (

		SELECT sale_date as inventory_date, product_id, latest_boh as boh, latest_boh- total_qantity_sold as eoh

		FROM boh_data)

	INSERT INTO inventory_daily

	SELECT * FROM final_cte;

END;

WITH sold_qty AS(
		SELECT product_id, sale_date , sum(qty) as qty_sold
		FROM stg_sales
		WHERE sale_date> '2025-11-18'   
		GROUP BY product_id, sale_date
		),
		boh_data as(
		SELECT a.sale_date, a.product_id, ISNULL(b.eoh,100) as latest_boh, a.qty_sold
		FROM sold_qty a
		LEFT JOIN inventory_daily b
		ON a.product_id=b.product_id AND 
			b.inventory_date= DATEADD(day,-1,a.sale_date)
		),
		final_cte as (
		SELECT sale_date as inventory_date, product_id, latest_boh as boh, latest_boh- qty_sold as eoh
		FROM boh_data)
	INSERT INTO inventory_daily
	SELECT * FROM final_cte;
-- End of query




select * from stg_sales

select * from etl_audit


update etl_audit 
set run_end='2025-12-07',
run_start='2025-12-07'
where audit_id=17

delete etl_audit where audit_id NOT IN (1,17);

update inventory_daily
set inventory_date='2025-11-18' , eoh=100

select * from inventory_daily

select * from fact_sales

delete from etl_audit where audit_id = 34;

delete from inventory_daily where inventory_date = '2025-11-19';
