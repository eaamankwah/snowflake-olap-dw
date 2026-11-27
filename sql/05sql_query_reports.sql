/* ==============================================================================
   DWH REPORTS
   Seven analytical reports covering business performance, weather-rating
   correlation, seasonal trends, and category resilience to rain.
   These queries can be saved as Snowflake VIEWS for direct Power BI connection.
   ============================================================================== */

ALTER WAREHOUSE YELP_WH SET WAREHOUSE_SIZE = 'SMALL';   

-- Report 1: Business Name, Temperature, Precipitation, and Ratings 

SELECT
    db.business_name,                            
    dl.city,                                      
    dl.state,                                    
    dl.region,                                    
    dd.full_date                              AS review_date,          
    dd.year,                                      
    dd.month_name,                                
    dd.season,                                    
    dd.is_weekend,                                
    --Temperature context columns ──────────────
    dw.temp_min                               AS daily_temp_min_f,     
    dw.temp_max                               AS daily_temp_max_f,     
    dw.temp_avg                               AS daily_temp_avg_f,    
    dw.weather_condition,                         
    -- ── Precipitation context columns ───
    dw.precipitation                          AS daily_precip_inches,  
    dw.is_rainy_day,                              
    -- ── Aggregated rating metrics ────────────────────────────
    COUNT(f.review_id)                        AS total_reviews,        
    ROUND(AVG(f.stars),  2)                   AS avg_rating,           
    MIN(f.stars)                              AS min_rating,           
    MAX(f.stars)                              AS max_rating,           
    SUM(f.useful_votes)                       AS total_useful_votes    
FROM       YELP_DW.DWH.FACT_REVIEW_WEATHER  f
JOIN       YELP_DW.DWH.DIM_BUSINESS         db ON f.business_key  = db.business_key   
JOIN       YELP_DW.DWH.DIM_DATE             dd ON f.date_key      = dd.date_key        
JOIN       YELP_DW.DWH.DIM_LOCATION         dl ON f.location_key  = dl.location_key   
LEFT JOIN  YELP_DW.DWH.DIM_WEATHER          dw ON f.weather_key   = dw.weather_key    
GROUP BY
    db.business_name, dl.city, dl.state, dl.region,
    dd.full_date, dd.year, dd.month_name, dd.season, dd.is_weekend,
    dw.temp_min, dw.temp_max, dw.temp_avg, dw.weather_condition,
    dw.precipitation, dw.is_rainy_day                                 
ORDER BY
    dd.full_date DESC,   
    avg_rating   DESC;  


-- Report 2: Weather Condition Impact on Average Rating 
SELECT
    dw.weather_condition,                   
    dw.is_rainy_day,                         
    COUNT(f.review_id)          AS total_reviews,   
    ROUND(AVG(f.stars), 3)      AS avg_rating,       
    ROUND(MIN(f.stars), 1)      AS min_rating,       
    ROUND(MAX(f.stars), 1)      AS max_rating,       
    ROUND(STDDEV(f.stars), 3)   AS rating_std_dev    
FROM       YELP_DW.DWH.FACT_REVIEW_WEATHER f
JOIN       YELP_DW.DWH.DIM_WEATHER         dw ON f.weather_key = dw.weather_key   
GROUP BY   dw.weather_condition, dw.is_rainy_day  
ORDER BY   avg_rating DESC;                         


-- Report 3: Seasonal Rating Trends by City
SELECT
    dl.city,                                
    dl.state,                               
    dd.season,                              
    dd.year,                                
    COUNT(f.review_id)          AS total_reviews,  
    ROUND(AVG(f.stars), 2)      AS avg_rating      
FROM       YELP_DW.DWH.FACT_REVIEW_WEATHER f
JOIN       YELP_DW.DWH.DIM_DATE            dd ON f.date_key     = dd.date_key      
JOIN       YELP_DW.DWH.DIM_LOCATION        dl ON f.location_key = dl.location_key  
GROUP BY   dl.city, dl.state, dd.season, dd.year   
ORDER BY   dl.city, dd.year, dd.season;            


--Report 4: Rainy Day vs. Dry Day Rating Comparison ───
SELECT
    IFF(dw.is_rainy_day, 'Rainy Day', 'Dry Day')  AS weather_type,   
    COUNT(f.review_id)                              AS total_reviews,  
    ROUND(AVG(f.stars), 3)                          AS avg_rating,     
    ROUND(
        100.0 * (
            MAX(IFF(NOT dw.is_rainy_day, AVG_STARS_DRY.avg_dry, NULL)) -  
            AVG(f.stars)                                                   
        ) / NULLIF(MAX(IFF(NOT dw.is_rainy_day, AVG_STARS_DRY.avg_dry, NULL)), 0)  
    , 2)                                            AS pct_drop_vs_dry  
FROM YELP_DW.DWH.FACT_REVIEW_WEATHER f
JOIN YELP_DW.DWH.DIM_WEATHER dw ON f.weather_key = dw.weather_key  
CROSS JOIN (
    -- Subquery: compute the overall dry-day average star rating once as a scalar.
    -- CROSS JOIN makes this single value available in every row without a self-join.
    SELECT ROUND(AVG(f2.stars), 3) AS avg_dry           
    FROM   YELP_DW.DWH.FACT_REVIEW_WEATHER f2
    JOIN   YELP_DW.DWH.DIM_WEATHER dw2 ON f2.weather_key = dw2.weather_key
    WHERE  dw2.is_rainy_day = FALSE                     
) AVG_STARS_DRY
GROUP BY dw.is_rainy_day  
ORDER BY avg_rating DESC;  


-- Report 5: Top Businesses by Average Rating (with Climate Context) ───
SELECT
    db.business_name,                                                   
    dl.city,                                                            
    dl.state,                                                            
    db.primary_category,                                                 
    db.has_eco_friendly,                                                 
    COUNT(f.review_id)                                AS total_reviews,             
    ROUND(AVG(f.stars), 2)                            AS avg_rating,                 
    ROUND(AVG(dw.temp_avg), 1)                        AS avg_temp_on_review_days_f,  
    ROUND(AVG(dw.precipitation), 3)                   AS avg_precip_on_review_days, 
    SUM(IFF(dw.is_rainy_day, 1, 0))                  AS rainy_day_review_count,  
    ROUND(
        SUM(IFF(dw.is_rainy_day, 1, 0)) * 100.0
        / NULLIF(COUNT(f.review_id), 0), 1
    )                                                  AS pct_reviews_on_rainy_days 
FROM       YELP_DW.DWH.FACT_REVIEW_WEATHER f
JOIN       YELP_DW.DWH.DIM_BUSINESS        db ON f.business_key  = db.business_key   
JOIN       YELP_DW.DWH.DIM_LOCATION        dl ON f.location_key  = dl.location_key   
LEFT JOIN  YELP_DW.DWH.DIM_WEATHER         dw ON f.weather_key   = dw.weather_key    
GROUP BY
    db.business_name, dl.city, dl.state, db.primary_category, db.has_eco_friendly
HAVING COUNT(f.review_id) >= 10       
ORDER BY avg_rating DESC              
LIMIT 50;                              


--Report 6: Monthly Trend — Precipitation vs. Average Rating ──
SELECT
    dd.year,                                          
    dd.month,                                         
    dd.month_name,                                    
    ROUND(SUM(dw.precipitation), 2)   AS total_monthly_precip_inches,  
    COUNT(f.review_id)                AS total_reviews,                
    ROUND(AVG(f.stars), 3)            AS avg_rating,                    
    ROUND(AVG(dw.temp_avg), 1)        AS avg_temp_f                     
FROM       YELP_DW.DWH.FACT_REVIEW_WEATHER f
JOIN       YELP_DW.DWH.DIM_DATE            dd ON f.date_key    = dd.date_key    
LEFT JOIN  YELP_DW.DWH.DIM_WEATHER         dw ON f.weather_key = dw.weather_key  
GROUP BY   dd.year, dd.month, dd.month_name   
ORDER BY   dd.year, dd.month;                 


--Report 7: Category Resilience to Rain ─────
SELECT
    db.primary_category,                        
    dw.is_rainy_day,                             
    COUNT(f.review_id)          AS total_reviews,   
    ROUND(AVG(f.stars), 3)      AS avg_rating       
FROM       YELP_DW.DWH.FACT_REVIEW_WEATHER f
JOIN       YELP_DW.DWH.DIM_BUSINESS        db ON f.business_key = db.business_key 
JOIN       YELP_DW.DWH.DIM_WEATHER         dw ON f.weather_key  = dw.weather_key   
WHERE      db.primary_category IS NOT NULL         
GROUP BY   db.primary_category, dw.is_rainy_day     
HAVING     COUNT(f.review_id) >= 5                
ORDER BY   db.primary_category, dw.is_rainy_day;


