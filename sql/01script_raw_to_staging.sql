/* ==============================================================================
   ENVIRONMENT SETUP
   Creates the database, three schemas (one per layer), and the virtual
   warehouse (compute engine) that will run all queries.
============================================================================== */

CREATE WAREHOUSE IF NOT EXISTS YELP_WH
    WAREHOUSE_SIZE = 'X-SMALL'   
    AUTO_SUSPEND   = 300          
    AUTO_RESUME    = TRUE;        

ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   

--Tell Snowflake to use this warehouse for all subsequent query execution.
USE WAREHOUSE YELP_WH;

--Create the top-level database that will contain all three schemas.
CREATE DATABASE IF NOT EXISTS YELP_DW;

--STAGING schema: raw data lands here straight from source files, unchanged.
CREATE SCHEMA IF NOT EXISTS YELP_DW.STAGING;

--ODS schema: cleaned, typed, normalized relational tables live here.
CREATE SCHEMA IF NOT EXISTS YELP_DW.ODS;

--DWH schema: star-schema fact and dimension tables for OLAP queries live here.
CREATE SCHEMA IF NOT EXISTS YELP_DW.DWH;

--Set the active database context so we don't need to prefix every object with YELP_DW.
USE DATABASE YELP_DW;

ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   -- 1 credit/hr; 

-- Named Stage Definitions ──────
-- Create the two internal stages that will receive uploaded files.
-- These act as a temporary holding area between your local machine and Snowflake tables.

-- Internal stage for all 6 Yelp JSON files (NDJSON: one JSON object per line).
CREATE OR REPLACE STAGE YELP_DW.STAGING.YELP_STAGE
    FILE_FORMAT = (
        TYPE              = 'JSON'   
        STRIP_OUTER_ARRAY = FALSE    
        STRIP_NULL_VALUES = FALSE    
    );

-- Internal stage for the 2 climate CSV files.
CREATE OR REPLACE STAGE YELP_DW.STAGING.CLIMATE_STAGE
    FILE_FORMAT = (
        TYPE        = 'CSV'   
        SKIP_HEADER = 1       
        FIELD_OPTIONALLY_ENCLOSED_BY = '"'  
    );

-- ─A.2  Staging Tables — 6 Yelp JSON Files
-- Stores one row per business location (~57K–150K rows).
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_BUSINESS (
    raw_data   VARIANT,                                    
    load_ts    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()  
);

-- Stores one row per customer review (~7M rows — the largest file in the dataset).
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_REVIEW (
    raw_data   VARIANT,                                    
    load_ts    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()  
);

-- Stores one row per Yelp user profile (~1–2M rows).
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_USER (
    raw_data   VARIANT,                                    
    load_ts    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP() 
);

-- Stores one row per business check-in record (~131K rows, but timestamps are packed).
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_CHECKIN (
    raw_data   VARIANT,                                   
    load_ts    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()  
);

-- Stores one row per user tip (~500K rows).
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_TIP (
    raw_data   VARIANT,                                   
    load_ts    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()  
);

-- Stores one row per business COVID policy record (~57K rows — smallest table).
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_COVID (
    raw_data   VARIANT,                                    
    load_ts    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP() 
);

-- ── Staging Tables — 2 Climate CSV Files ──
-- Holds daily precipitation measurements in inches.
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_PRECIPITATION (
    date                 VARCHAR(8),   
    precipitation        FLOAT,        
    precipitation_normal FLOAT,        
    load_ts              TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP() 
);

-- Holds daily temperature measurements in degrees Fahrenheit.
CREATE OR REPLACE TABLE YELP_DW.STAGING.STG_TEMPERATURE (
    date         VARCHAR(8),   
    min          FLOAT,        
    max          FLOAT,        
    normal_min   FLOAT,        
    normal_max   FLOAT,        
    load_ts      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()  
);

-- PUT Commands — Upload Local Files to Snowflake Stages ────────────────
-- Upload business.json (~200 MB, ~57K–150K records)

put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/yelp/business.json
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 4;  
                                                       

-- Upload review.json (~4–6 GB, ~7M records) — the largest and slowest upload
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/yelp/review.json
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 16;     
                                                        

-- Upload user.json (~3–4 GB, ~1–2M records) — second largest file
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/yelp/user.json
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 16;                                                        

-- Upload checkin.json (~400 MB, ~131K records with packed timestamp strings)
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/yelp/checkin.json
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 4;                                                              

-- Upload tip.json (~300 MB, ~500K records)
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/yelp/tip.json
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 4;      


-- Upload covid_19.json (~20 MB, ~57K records) — smallest Yelp JSON file
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/yelp/covid_19.json
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 4;  
                                                        

-- Upload precipitation-inch.csv (~50 KB — tiny file)
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/climate/precipitation-inch.csv
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                    
PARALLEL      = 4;                                                                     

-- Upload temperature-degreef.csv (~50 KB — tiny file)
put file:///Users/edwardamankwah/Documents/masters_ai/elective/data_architect/design_data_systems/dw_project/data/climate/temperature-degreef.csv
AUTO_COMPRESS = TRUE                                                        
OVERWRITE     = TRUE                                                        
PARALLEL      = 4;

                                                                 
-- Verify staged files before loading 
LIST @YELP_DW.STAGING.YELP_STAGE;      
LIST @YELP_DW.STAGING.CLIMATE_STAGE;   


-- Load business.json from stage → STG_BUSINESS table.
COPY INTO YELP_DW.STAGING.STG_BUSINESS
    FROM  @YELP_DW.STAGING.YELP_STAGE/business.json.gz   
    FILE_FORMAT = (TYPE = 'JSON');                        

-- Load review.json from stage → STG_REVIEW table.
COPY INTO YELP_DW.STAGING.STG_REVIEW
    FROM  @YELP_DW.STAGING.YELP_STAGE/review.json.gz     
    FILE_FORMAT = (TYPE = 'JSON');                        

-- Load user.json from stage → STG_USER table.
COPY INTO YELP_DW.STAGING.STG_USER
    FROM  @YELP_DW.STAGING.YELP_STAGE/user.json.gz       
    FILE_FORMAT = (TYPE = 'JSON');                         

-- Load checkin.json from stage → STG_CHECKIN table.
COPY INTO YELP_DW.STAGING.STG_CHECKIN
    FROM  @YELP_DW.STAGING.YELP_STAGE/checkin.json.gz    
    FILE_FORMAT = (TYPE = 'JSON');                         

-- Load tip.json from stage → STG_TIP table.
COPY INTO YELP_DW.STAGING.STG_TIP
    FROM  @YELP_DW.STAGING.YELP_STAGE/tip.json.gz        
    FILE_FORMAT = (TYPE = 'JSON');                         

-- Load covid_19.json from stage → STG_COVID table.
COPY INTO YELP_DW.STAGING.STG_COVID
    FROM  @YELP_DW.STAGING.YELP_STAGE/covid_19.json.gz  
    FILE_FORMAT = (TYPE = 'JSON');                         

-- Load precipitation CSV from stage → STG_PRECIPITATION table.
COPY INTO YELP_DW.STAGING.STG_PRECIPITATION (date, precipitation, precipitation_normal)
    FROM  @YELP_DW.STAGING.CLIMATE_STAGE/precipitation-inch.csv.gz   --
    FILE_FORMAT = (TYPE = 'CSV' SKIP_HEADER = 1);                      

-- Load temperature CSV from stage → STG_TEMPERATURE table.
COPY INTO YELP_DW.STAGING.STG_TEMPERATURE (date, min, max, normal_min, normal_max)
    FROM  @YELP_DW.STAGING.CLIMATE_STAGE/temperature-degreef.csv.gz   
    FILE_FORMAT = (TYPE = 'CSV' SKIP_HEADER = 1);                       

--Post-load row-count verification ──
SELECT 'STG_BUSINESS'     AS table_name, COUNT(*) AS rows_count FROM YELP_DW.STAGING.STG_BUSINESS     UNION ALL
SELECT 'STG_REVIEW',                     COUNT(*)         FROM YELP_DW.STAGING.STG_REVIEW        UNION ALL
SELECT 'STG_USER',                       COUNT(*)         FROM YELP_DW.STAGING.STG_USER          UNION ALL
SELECT 'STG_CHECKIN',                    COUNT(*)         FROM YELP_DW.STAGING.STG_CHECKIN       UNION ALL
SELECT 'STG_TIP',                        COUNT(*)         FROM YELP_DW.STAGING.STG_TIP           UNION ALL
SELECT 'STG_COVID',                      COUNT(*)         FROM YELP_DW.STAGING.STG_COVID         UNION ALL
SELECT 'STG_PRECIPITATION',              COUNT(*)         FROM YELP_DW.STAGING.STG_PRECIPITATION  UNION ALL
SELECT 'STG_TEMPERATURE',                COUNT(*)         FROM YELP_DW.STAGING.STG_TEMPERATURE
ORDER BY 1; 





