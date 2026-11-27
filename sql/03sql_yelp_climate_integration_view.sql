/* ==============================================================================
   ODS INTEGRATION VIEW
   Creates a unified view that joins Yelp REVIEW, BUSINESS, TEMPERATURE,
   and PRECIPITATION on the review date. This is the primary query surface for:
     • Ad-hoc analysis in the ODS layer
     • Feeding the DWH fact table load in Section C2
   Using a VIEW (not a table) means it always reflects the latest ODS data.
   ============================================================================== */

-- CREATE VIEW is pure DDL: the SQL definition is stored but not executed.
-- Sizing at query time: if querying this view ad-hoc on 7M reviews, use SMALL.
ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'X-SMALL';   

CREATE OR REPLACE VIEW YELP_DW.ODS.V_REVIEW_CLIMATE AS
SELECT
    --Review identifiers and core fields
    r.review_id,                
    r.user_id,                  
    r.business_id,              
    r.stars,                    
    r.review_date,              
    r.review_text,              
    r.useful,                  
    r.funny,                    
    r.cool,                    

    --Business attributes (INNER JOIN on business_id) 
    b.name             AS business_name,   
    b.city,                                
    b.state,                               
    b.postal_code,                         
    b.latitude,                            
    b.longitude,                           
    b.categories,                          
    b.is_open,                            
    b.attributes,                          

    --Temperature data (LEFT JOIN on review_date = temp_date) 
    t.temp_min,                            
    t.temp_max,                            
    t.temp_avg,                           
    t.weather_condition,                  
    t.normal_min,                          
    t.normal_max,                          

    --Precipitation data (LEFT JOIN on review_date = precip_date) ───
    p.precipitation,                       
    p.precipitation_normal,                
    p.is_rainy_day,                        

    --Derived season label (computed inline from review month) ────
    CASE
        WHEN MONTH(r.review_date) IN (12, 1, 2) THEN 'Winter'  
        WHEN MONTH(r.review_date) IN (3,  4, 5) THEN 'Spring'  
        WHEN MONTH(r.review_date) IN (6,  7, 8) THEN 'Summer'  
        ELSE 'Fall'                                            
    END                AS season    

FROM       YELP_DW.ODS.REVIEW        r                       
JOIN       YELP_DW.ODS.BUSINESS      b  ON r.business_id  = b.business_id   
LEFT JOIN  YELP_DW.ODS.TEMPERATURE   t  ON r.review_date  = t.temp_date      
LEFT JOIN  YELP_DW.ODS.PRECIPITATION p  ON r.review_date  = p.precip_date;  




