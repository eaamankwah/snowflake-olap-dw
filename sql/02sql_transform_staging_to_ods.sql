ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';  

-- Switch active schema to ODS so we don't need to prefix every table name.
USE SCHEMA YELP_DW.ODS;

-- BUSINESS ───
CREATE OR REPLACE TABLE YELP_DW.ODS.BUSINESS (
    business_id    VARCHAR(22)   NOT NULL,   
    name           VARCHAR(255),             
    address        VARCHAR(500),             
    city           VARCHAR(100),             
    state          VARCHAR(2),               
    postal_code    VARCHAR(10),              
    latitude       FLOAT,                    
    longitude      FLOAT,                    
    stars          FLOAT,                    
    review_count   INT,                     
    is_open        BOOLEAN,                  
    categories     ARRAY,                    
    attributes     VARIANT,                  
    hours          VARIANT,                  
    CONSTRAINT pk_business PRIMARY KEY (business_id)  
);

--CUSTOMER (sourced from user.json) 
CREATE OR REPLACE TABLE YELP_DW.ODS.CUSTOMER (
    user_id           VARCHAR(22)   NOT NULL,  
    name              VARCHAR(255),            
    review_count      INT,                     
    yelping_since     DATE,                    
    fans              INT,                     
    average_stars     FLOAT,                   
    useful            INT,                     
    funny             INT,                    
    cool              INT,                     
    elite             ARRAY,                   
    CONSTRAINT pk_customer PRIMARY KEY (user_id) 
);

-- REVIEW ──
CREATE OR REPLACE TABLE YELP_DW.ODS.REVIEW (
    review_id      VARCHAR(22)   NOT NULL,  
    user_id        VARCHAR(22),             
    business_id    VARCHAR(22),             
    stars          INT,                     
    review_date    DATE,                    
    review_text    TEXT,                    
    useful         INT,                     
    funny          INT,                     
    cool           INT,                     
    CONSTRAINT pk_review      PRIMARY KEY (review_id),                                               
    CONSTRAINT fk_review_biz  FOREIGN KEY (business_id) REFERENCES YELP_DW.ODS.BUSINESS(business_id), 
    CONSTRAINT fk_review_usr  FOREIGN KEY (user_id)     REFERENCES YELP_DW.ODS.CUSTOMER(user_id)      
);

--TIP ──
CREATE OR REPLACE TABLE YELP_DW.ODS.TIP (
    tip_id            INT AUTOINCREMENT,   
    business_id       VARCHAR(22),         
    user_id           VARCHAR(22),        
    tip_text          TEXT,                
    tip_date          DATE,                
    compliment_count  INT,                 
    CONSTRAINT pk_tip      PRIMARY KEY (tip_id),                                                   
    CONSTRAINT fk_tip_biz  FOREIGN KEY (business_id) REFERENCES YELP_DW.ODS.BUSINESS(business_id),  
    CONSTRAINT fk_tip_usr  FOREIGN KEY (user_id)     REFERENCES YELP_DW.ODS.CUSTOMER(user_id)       
);

-- CHECK_IN ───────
CREATE OR REPLACE TABLE YELP_DW.ODS.CHECK_IN (
    checkin_id        INT AUTOINCREMENT,  
    business_id       VARCHAR(22),        
    checkin_datetime  TIMESTAMP_NTZ,     
    checkin_date      DATE,               
    checkin_hour      INT,               
    day_of_week       VARCHAR(10),        
    CONSTRAINT pk_checkin     PRIMARY KEY (checkin_id),                                              
    CONSTRAINT fk_checkin_biz FOREIGN KEY (business_id) REFERENCES YELP_DW.ODS.BUSINESS(business_id)  
);

--COVID (1:1 relationship with BUSINESS) ───
CREATE OR REPLACE TABLE YELP_DW.ODS.COVID (
    covid_id              INT AUTOINCREMENT,    
    business_id           VARCHAR(22)   UNIQUE, 
    highlights            VARCHAR(500),          
    delivery_or_takeout   BOOLEAN,               
    grubhub_enabled       BOOLEAN,               
    call_to_action        VARCHAR(500),           
    request_a_quote       BOOLEAN,               
    covid_banner          VARCHAR(500),          
    temporary_closed      BOOLEAN,               
    virtual_services      BOOLEAN,               
    CONSTRAINT pk_covid     PRIMARY KEY (covid_id),                                                  
    CONSTRAINT fk_covid_biz FOREIGN KEY (business_id) REFERENCES YELP_DW.ODS.BUSINESS(business_id) 
);

--PRECIPITATION ────
CREATE OR REPLACE TABLE YELP_DW.ODS.PRECIPITATION (
    precip_id             INT AUTOINCREMENT,   
    precip_date           DATE          UNIQUE,  
    precipitation         FLOAT,                 
    precipitation_normal  FLOAT,                 
    is_rainy_day          BOOLEAN,              
    CONSTRAINT pk_precipitation PRIMARY KEY (precip_id) 
);

--TEMPERATURE ───────
CREATE OR REPLACE TABLE YELP_DW.ODS.TEMPERATURE (
    temp_id           INT AUTOINCREMENT,    
    temp_date         DATE          UNIQUE,  
    temp_min          FLOAT,                 
    temp_max          FLOAT,                 
    normal_min        FLOAT,                 
    normal_max        FLOAT,                
    temp_avg          FLOAT,                 
    weather_condition VARCHAR(50),           
    CONSTRAINT pk_temperature PRIMARY KEY (temp_id)
);

/* ==============================================================================
 ODS JSON PARSING
   Transforms raw VARIANT columns from Staging into typed ODS columns.
============================================================================== */

ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';  

INSERT INTO YELP_DW.ODS.BUSINESS
SELECT
    raw_data:business_id::VARCHAR(22)            AS business_id,    
    raw_data:name::VARCHAR(255)                  AS name,           
    raw_data:address::VARCHAR(500)               AS address,        
    raw_data:city::VARCHAR(100)                  AS city,           
    raw_data:state::VARCHAR(2)                   AS state,          
    raw_data:postal_code::VARCHAR(10)            AS postal_code,    
    raw_data:latitude::FLOAT                     AS latitude,       
    raw_data:longitude::FLOAT                    AS longitude,     
    raw_data:stars::FLOAT                        AS stars,          
    raw_data:review_count::INT                   AS review_count,   
    IFF(raw_data:is_open::INT = 1, TRUE, FALSE)  AS is_open,        
    raw_data:categories                          AS categories,     
    raw_data:attributes                          AS attributes,    
    raw_data:hours                               AS hours         
FROM YELP_DW.STAGING.STG_BUSINESS
WHERE raw_data:business_id IS NOT NULL;  

-- CUSTOMER: X-SMALL sufficient ────
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';  

INSERT INTO YELP_DW.ODS.CUSTOMER
SELECT
    raw_data:user_id::VARCHAR(22)                AS user_id,        
    raw_data:name::VARCHAR(255)                  AS name,           
    raw_data:review_count::INT                   AS review_count,   
    TO_DATE(raw_data:yelping_since::STRING)      AS yelping_since,  
    raw_data:fans::INT                           AS fans,           
    raw_data:average_stars::FLOAT                AS average_stars,  
    raw_data:useful::INT                         AS useful,         
    raw_data:funny::INT                          AS funny,          
    raw_data:cool::INT                           AS cool,           
    raw_data:elite                               AS elite           
FROM YELP_DW.STAGING.STG_USER
WHERE raw_data:user_id IS NOT NULL;   

--REVIEW: Scale UP to SMALL before inserting ────
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'SMALL';  

INSERT INTO YELP_DW.ODS.REVIEW
SELECT
    raw_data:review_id::VARCHAR(22)              AS review_id,     
    raw_data:user_id::VARCHAR(22)                AS user_id,        
    raw_data:business_id::VARCHAR(22)            AS business_id,    
    raw_data:stars::INT                          AS stars,          
    TO_DATE(raw_data:date::STRING)               AS review_date,    
    raw_data:text::TEXT                          AS review_text,    
    raw_data:useful::INT                         AS useful,        
    raw_data:funny::INT                          AS funny,          
    raw_data:cool::INT                           AS cool           
FROM YELP_DW.STAGING.STG_REVIEW
WHERE raw_data:review_id IS NOT NULL;   --

-- Scale back DOWN after REVIEW insert completes.
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   

--TIP: X-SMALL sufficient ──
INSERT INTO YELP_DW.ODS.TIP (business_id, user_id, tip_text, tip_date, compliment_count)
SELECT
    raw_data:business_id::VARCHAR(22)            AS business_id,       
    raw_data:user_id::VARCHAR(22)                AS user_id,           
    raw_data:text::TEXT                          AS tip_text,          
    TO_DATE(raw_data:date::STRING)               AS tip_date,          
    raw_data:compliment_count::INT               AS compliment_count   
FROM YELP_DW.STAGING.STG_TIP
WHERE raw_data:business_id IS NOT NULL;   

--CHECK_IN: Scale UP to MEDIUM — most memory-intensive step ────────
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'MEDIUM';   

INSERT INTO YELP_DW.ODS.CHECK_IN (business_id, checkin_datetime, checkin_date, checkin_hour, day_of_week)
SELECT
    raw_data:business_id::VARCHAR(22)                          AS business_id,       
    TRY_TO_TIMESTAMP(TRIM(f.value::STRING))                    AS checkin_datetime,  
    TRY_TO_DATE(TRIM(f.value::STRING))                         AS checkin_date,      
    HOUR(TRY_TO_TIMESTAMP(TRIM(f.value::STRING)))              AS checkin_hour,      
    DAYNAME(TRY_TO_DATE(TRIM(f.value::STRING)))                AS day_of_week        
FROM YELP_DW.STAGING.STG_CHECKIN,
    LATERAL FLATTEN(INPUT => SPLIT(raw_data:date::STRING, ',')) f  
WHERE raw_data:business_id IS NOT NULL                             
  AND TRY_TO_TIMESTAMP(TRIM(f.value::STRING)) IS NOT NULL;      

-- Scale back DOWN after CHECK_IN insert completes.
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';  

--COVID: X-SMALL sufficient ────
INSERT INTO YELP_DW.ODS.COVID
    (business_id, highlights, delivery_or_takeout, grubhub_enabled,
     call_to_action, request_a_quote, covid_banner, temporary_closed, virtual_services)
SELECT
    raw_data:business_id::VARCHAR(22)                              AS business_id,          
    raw_data:highlights::VARCHAR(500)                              AS highlights,            
    raw_data:'delivery or takeout'::BOOLEAN                        AS delivery_or_takeout,   
    raw_data:'Grubhub enabled'::BOOLEAN                            AS grubhub_enabled,       
    raw_data:'Call To Action enabled'::VARCHAR(500)                AS call_to_action,        
    raw_data:'Request a Quote Enabled'::BOOLEAN                    AS request_a_quote,       
    raw_data:'Covid Banner'::VARCHAR(500)                          AS covid_banner,          
    IFF(LOWER(raw_data:'Temporary Closed Until'::STRING) = 'true',
        TRUE, FALSE)                                               AS temporary_closed,      
    raw_data:'Virtual Services Offered'::BOOLEAN                   AS virtual_services      
FROM YELP_DW.STAGING.STG_COVID
WHERE raw_data:business_id IS NOT NULL;  


/* ==============================================================================
   ODS CLIMATE DATA LOAD
   Transforms raw CSV climate data from Staging into clean ODS tables.
============================================================================== */

-- X-SMALL confirmed: climate tables are small (thousands of rows).
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   

--PRECIPITATION: 
INSERT INTO YELP_DW.ODS.PRECIPITATION (precip_date, precipitation, precipitation_normal, is_rainy_day)
SELECT
    TO_DATE(date, 'YYYYMMDD')                              AS precip_date,            
    NULLIF(precipitation, -9999)                           AS precipitation,          
    NULLIF(precipitation_normal, -9999)                    AS precipitation_normal,   
    IFF(NULLIF(precipitation, -9999) > 0, TRUE, FALSE)    AS is_rainy_day           
FROM YELP_DW.STAGING.STG_PRECIPITATION
WHERE date IS NOT NULL            
  AND LENGTH(TRIM(date)) = 8;    

--TEMPERATURE: Parse dates, handle -9999, derive avg and condition ──
INSERT INTO YELP_DW.ODS.TEMPERATURE
    (temp_date, temp_min, temp_max, normal_min, normal_max, temp_avg, weather_condition)
SELECT
    TO_DATE(date, 'YYYYMMDD')                              AS temp_date,         
    NULLIF(min, -9999)                                     AS temp_min,           
    NULLIF(max, -9999)                                     AS temp_max,          
    NULLIF(normal_min, -9999)                              AS normal_min,         
    NULLIF(normal_max, -9999)                              AS normal_max,        
    (NULLIF(min, -9999) + NULLIF(max, -9999)) / 2.0       AS temp_avg,           
    CASE                                                                           
        WHEN NULLIF(max, -9999) >= 95 THEN 'Extreme Heat'  
        WHEN NULLIF(max, -9999) >= 75 THEN 'Warm'         
        WHEN NULLIF(max, -9999) >= 55 THEN 'Mild'          
        WHEN NULLIF(max, -9999) >= 32 THEN 'Cold'         
        WHEN NULLIF(max, -9999) <  32 THEN 'Freezing'     
        ELSE 'Unknown'                                    
    END                                                    AS weather_condition
FROM YELP_DW.STAGING.STG_TEMPERATURE
WHERE date IS NOT NULL        
AND LENGTH(TRIM(date)) = 8; 

