-- X-SMALL confirmed for all 5 dimension table loads.
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   

-- Switch context to the DWH schema for all subsequent DDL/DML.
USE SCHEMA YELP_DW.DWH;

--DIM_DATE ────
CREATE OR REPLACE TABLE YELP_DW.DWH.DIM_DATE (
    date_key       INT           NOT NULL,   
    full_date      DATE,                     
    year           INT,                      
    quarter        INT,                      
    month          INT,                      
    month_name     VARCHAR(20),             
    day_of_week    VARCHAR(15),              
    day_of_month   INT,                      
    is_weekend     BOOLEAN,                  
    season         VARCHAR(10),              
    CONSTRAINT pk_dim_date PRIMARY KEY (date_key)  
);

-- DISTINCT on ~7M review rows produces only a few thousand unique dates 
INSERT INTO YELP_DW.DWH.DIM_DATE
SELECT DISTINCT
    TO_NUMBER(TO_CHAR(review_date, 'YYYYMMDD'))          AS date_key,      -
    review_date                                           AS full_date,     
    YEAR(review_date)                                     AS year,          
    QUARTER(review_date)                                  AS quarter,       
    MONTH(review_date)                                    AS month,         
    MONTHNAME(review_date)                                AS month_name,    
    DAYNAME(review_date)                                  AS day_of_week,   
    DAY(review_date)                                      AS day_of_month,  
    IFF(DAYOFWEEK(review_date) IN (0, 6), TRUE, FALSE)   AS is_weekend,    
    CASE
        WHEN MONTH(review_date) IN (12, 1, 2) THEN 'Winter'   
        WHEN MONTH(review_date) IN (3,  4, 5) THEN 'Spring'   
        WHEN MONTH(review_date) IN (6,  7, 8) THEN 'Summer'   
        ELSE 'Fall'                                           
    END                                                   AS season
FROM YELP_DW.ODS.REVIEW
WHERE review_date IS NOT NULL;   

--DIM_BUSINESS ─────────
CREATE OR REPLACE TABLE YELP_DW.DWH.DIM_BUSINESS (
    business_key       INT AUTOINCREMENT,   
    business_id        VARCHAR(22),          
    business_name      VARCHAR(255),         
    primary_category   VARCHAR(255),         
    is_open            BOOLEAN,              
    has_eco_friendly   BOOLEAN,              
    CONSTRAINT pk_dim_business PRIMARY KEY (business_key) 
);

INSERT INTO YELP_DW.DWH.DIM_BUSINESS
    (business_id, business_name, primary_category, is_open, has_eco_friendly)
SELECT
    business_id,                                                             
    name,                                                                    
    TRY_CAST(categories[0]::STRING AS VARCHAR(255))              AS primary_category,   
    is_open,                                                                 
    IFF(CONTAINS(LOWER(IFNULL(attributes::STRING, '')), 'eco'),
        TRUE, FALSE)                                              AS has_eco_friendly   
FROM YELP_DW.ODS.BUSINESS;

--DIM_CUSTOMER ────
CREATE OR REPLACE TABLE YELP_DW.DWH.DIM_CUSTOMER (
    customer_key    INT AUTOINCREMENT,  
    user_id         VARCHAR(22),         
    customer_name   VARCHAR(255),        
    yelping_since   DATE,                
    elite_status    BOOLEAN,             
    average_stars   FLOAT,               
    CONSTRAINT pk_dim_customer PRIMARY KEY (customer_key)  
);

INSERT INTO YELP_DW.DWH.DIM_CUSTOMER
    (user_id, customer_name, yelping_since, elite_status, average_stars)
SELECT
    user_id,                                                         
    name,                                                            
    yelping_since,                                                   
    IFF(ARRAY_SIZE(elite) > 0, TRUE, FALSE) AS elite_status,        
    average_stars                                                    
FROM YELP_DW.ODS.CUSTOMER;

--DIM_LOCATION ─────────────
CREATE OR REPLACE TABLE YELP_DW.DWH.DIM_LOCATION (
    location_key   INT AUTOINCREMENT,  
    city           VARCHAR(100),       
    state          VARCHAR(2),          
    postal_code    VARCHAR(10),         
    latitude       FLOAT,               
    longitude      FLOAT,               
    region         VARCHAR(50),         
    CONSTRAINT pk_dim_location PRIMARY KEY (location_key)  -
);

INSERT INTO YELP_DW.DWH.DIM_LOCATION
    (city, state, postal_code, latitude, longitude, region)
SELECT DISTINCT
    city,                                                            
    state,                                                           
    postal_code,                                                     
    AVG(latitude)  OVER (PARTITION BY postal_code) AS latitude,     
    AVG(longitude) OVER (PARTITION BY postal_code) AS longitude,    
    CASE
        WHEN state IN ('CA', 'WA', 'OR', 'AZ', 'NV', 'HI', 'AK') THEN 'West'         
        WHEN state IN ('TX', 'FL', 'GA', 'NC', 'TN', 'SC', 'LA', 'AL', 'MS', 'AR', 'OK') THEN 'South'  
        WHEN state IN ('NY', 'PA', 'MA', 'NJ', 'CT', 'RI', 'NH', 'VT', 'ME', 'MD', 'DE', 'OH') THEN 'Northeast'  
        ELSE 'Midwest'                                               
    END AS region
FROM YELP_DW.ODS.BUSINESS;   -- Source: all unique business locations in the ODS

--DIM_WEATHER ─────────────────
CREATE OR REPLACE TABLE YELP_DW.DWH.DIM_WEATHER (
    weather_key        INT AUTOINCREMENT,   
    weather_date       DATE          UNIQUE,  
    temp_min           FLOAT,                 
    temp_max           FLOAT,                 
    temp_avg           FLOAT,                 
    weather_condition  VARCHAR(50),           
    precipitation      FLOAT,                 
    is_rainy_day       BOOLEAN,               
    CONSTRAINT pk_dim_weather PRIMARY KEY (weather_key)  
);

--Combine ODS.TEMPERATURE and ODS.PRECIPITATION into a single weather row per date.
INSERT INTO YELP_DW.DWH.DIM_WEATHER
    (weather_date, temp_min, temp_max, temp_avg, weather_condition, precipitation, is_rainy_day)
SELECT
    t.temp_date,                                     
    t.temp_min,                                      
    t.temp_max,                                      
    t.temp_avg,                                      
    t.weather_condition,                             
    p.precipitation,                                 
    IFNULL(p.is_rainy_day, FALSE) AS is_rainy_day   
FROM      YELP_DW.ODS.TEMPERATURE   t              
LEFT JOIN YELP_DW.ODS.PRECIPITATION p ON t.temp_date = p.precip_date;  


/* ==============================================================================
   DWH FACT TABLE
   FACT_REVIEW_WEATHER is the central table of the star schema.
   Grain: one row per review.
============================================================================== */

-- Scale UP to MEDIUM before the FACT INSERT — this step must not be skipped.
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'MEDIUM';   

CREATE OR REPLACE TABLE YELP_DW.DWH.FACT_REVIEW_WEATHER (
    review_id        VARCHAR(22)   NOT NULL,   
    business_key     INT,                       
    customer_key     INT,                       
    date_key         INT,                       
    location_key     INT,                       
    weather_key      INT,                       
    --Additive measures — these can be summed or averaged across any dimension combination ──
    stars            INT,                       
    useful_votes     INT,                       
    funny_votes      INT,                       
    cool_votes       INT,                       
    review_text      TEXT,                     
    CONSTRAINT pk_fact_review   PRIMARY KEY (review_id),                                                               
    CONSTRAINT fk_fact_biz      FOREIGN KEY (business_key)  REFERENCES YELP_DW.DWH.DIM_BUSINESS(business_key),        
    CONSTRAINT fk_fact_cust     FOREIGN KEY (customer_key)  REFERENCES YELP_DW.DWH.DIM_CUSTOMER(customer_key),       
    CONSTRAINT fk_fact_date     FOREIGN KEY (date_key)      REFERENCES YELP_DW.DWH.DIM_DATE(date_key),                
    CONSTRAINT fk_fact_loc      FOREIGN KEY (location_key)  REFERENCES YELP_DW.DWH.DIM_LOCATION(location_key),        
    CONSTRAINT fk_fact_weather  FOREIGN KEY (weather_key)   REFERENCES YELP_DW.DWH.DIM_WEATHER(weather_key)          
);

-- Populate the fact table by resolving every ODS natural key to its DWH surrogate key.
INSERT INTO YELP_DW.DWH.FACT_REVIEW_WEATHER
SELECT
    r.review_id,                   
    db.business_key,               
    dc.customer_key,               
    dd.date_key,                   
    dl.location_key,               
    dw.weather_key,                
    r.stars,                       
    r.useful     AS useful_votes,  
    r.funny      AS funny_votes,   
    r.cool       AS cool_votes,    
    r.review_text                  
FROM       YELP_DW.ODS.REVIEW            r                            
JOIN       YELP_DW.DWH.DIM_BUSINESS      db  ON r.business_id = db.business_id                  
JOIN       YELP_DW.DWH.DIM_CUSTOMER      dc  ON r.user_id     = dc.user_id                      
JOIN       YELP_DW.DWH.DIM_DATE          dd  ON TO_NUMBER(TO_CHAR(r.review_date, 'YYYYMMDD')) = dd.date_key  
JOIN       YELP_DW.ODS.BUSINESS           b  ON r.business_id = b.business_id                   
JOIN       YELP_DW.DWH.DIM_LOCATION      dl  ON b.city        = dl.city                         
                                             AND b.state       = dl.state                        
LEFT JOIN  YELP_DW.DWH.DIM_WEATHER       dw  ON r.review_date = dw.weather_date;                

-- Scale back DOWN to X-SMALL immediately after the FACT INSERT completes.
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   

-- Lower counts indicate JOIN mismatches — check for missing dimension records.
SELECT 'FACT_REVIEW_WEATHER' AS table_name, COUNT(*) AS rows_rows FROM YELP_DW.DWH.FACT_REVIEW_WEATHER UNION ALL
SELECT 'DIM_BUSINESS',                       COUNT(*) FROM YELP_DW.DWH.DIM_BUSINESS  UNION ALL
SELECT 'DIM_CUSTOMER',                       COUNT(*) FROM YELP_DW.DWH.DIM_CUSTOMER  UNION ALL
SELECT 'DIM_DATE',                           COUNT(*) FROM YELP_DW.DWH.DIM_DATE      UNION ALL
SELECT 'DIM_LOCATION',                       COUNT(*) FROM YELP_DW.DWH.DIM_LOCATION  UNION ALL
SELECT 'DIM_WEATHER',                        COUNT(*) FROM YELP_DW.DWH.DIM_WEATHER
ORDER BY 1; 

