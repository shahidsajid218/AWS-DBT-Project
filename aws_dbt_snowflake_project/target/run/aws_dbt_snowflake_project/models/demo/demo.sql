
  create or replace   view AIRBNB.dbt_schema.demo
  
  
  
  
  as (
    SELECT * from AIRBNB.STAGING.LISTINGS
  );

