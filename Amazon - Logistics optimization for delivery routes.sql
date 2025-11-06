use amazon_logistics;
select * from warehouses;
select * from routes;
select * from deliveryagents;
select * from orders;
select * from shipmenttrackingtable;

-- identify duplicate Order_Id records from orders table
select Order_ID, count(*) as dup_orders from orders Group by Order_ID;

-- Delete Duplicate Order_ID records from orders table
WITH DuplicateRows AS (
    SELECT 
        Order_ID,
        Customer_ID,
        Warehouse_ID,
        Route_ID,
        Order_Date,
        Expected_Delivery_Date,
        Actual_Delivery_Date,
        Delivery_Status,
        ROW_NUMBER() OVER (PARTITION BY Order_ID ORDER BY Order_Date) AS row_num
    FROM Orders
)
DELETE FROM Orders
WHERE Order_ID IN (
    SELECT Order_ID FROM DuplicateRows WHERE row_num > 1 );

-- Replace null Traffic_Delay_Min with the average delay for that route.
UPDATE routes
JOIN (
    SELECT AVG(Traffic_Delay_Min) AS avg_delay
    FROM routes
    WHERE Traffic_Delay_Min IS NOT NULL
) AS avg_table
SET routes.Traffic_Delay_Min = avg_table.avg_delay
WHERE routes.Traffic_Delay_Min IS NULL;
    
-- Convert all date columns into YYYY-MM-DD format using SQL functions.
UPDATE orders
SET 
    Order_Date = STR_TO_DATE(Order_Date, '%d/%m/%Y'),
    Expected_Delivery_Date = STR_TO_DATE(Expected_Delivery_Date, '%d/%m/%Y'),
    Actual_Delivery_Date = STR_TO_DATE(Actual_Delivery_Date, '%d/%m/%Y');
    
UPDATE shipmenttrackingtable
SET 
    Checkpoint_Time = STR_TO_DATE(Checkpoint_Time, '%d/%m/%Y');
    
-- Ensure that no Actual_Delivery_Date is before Order_Date (flag such records).
select Order_ID, Expected_Delivery_Date, Actual_Delivery_Date, Delivery_Status,
case 
when Actual_Delivery_Date < Order_Date then 1
else 0
end as flagged
from orders;

-- Task 2: Delivery Delay Analysis
-- Calculate delivery delay (in days) for each order
select order_ID, datediff(Actual_Delivery_Date, Expected_Delivery_Date) as Delivery_Delay 
from orders
order by Delivery_Delay DESC;

-- Find Top 10 delayed routes based on average delay days
SELECT 
    Route_ID,
    ROUND(AVG(DATEDIFF(Actual_Delivery_Date, Expected_Delivery_Date)), 2) AS total_Route_Delay
FROM
    orders
GROUP BY Route_ID
ORDER BY total_Route_Delay DESC
LIMIT 10;

--  Use window functions to rank all orders by delay within each warehouse.
select Order_ID, Warehouse_ID, datediff(Actual_Delivery_Date, Expected_Delivery_Date) as delay,
dense_rank() over (
	partition by Warehouse_ID order by DATEDIFF(Actual_Delivery_Date, Expected_Delivery_Date) DESC
    ) as Delay_rnk
from orders;

-- For each route, calculate: Average delivery time (in days).
SELECT 
    Route_ID,
    AVG(DATEDIFF(Actual_Delivery_Date,
            Expected_Delivery_Date)) AS Avg_Delivery_Time
FROM
    orders
GROUP BY Route_ID
ORDER BY Avg_Delivery_Time DESC;

-- For each route, calculate: Average traffic delay.
SELECT 
    Route_ID, ROUND(AVG(Traffic_Delay_Min), 2) AS Avg_Traffic_DelayInMin
FROM
    routes
GROUP BY Route_ID;

-- For each route, calculate: Distance-to-time efficiency ratio: Distance_KM / Average_Travel_Time_Min.
SELECT 
    Route_ID,
    ROUND((Distance_KM / Average_Travel_Time_Min), 2) AS DistToTime_Eff_Ratio
FROM
    routes
ORDER BY DistToTime_Eff_Ratio DESC;

/* checking for orphaned Route_ID's in orders table. 
Filters only those rows where the join failed—i.e., Orders.Route_ID has no corresponding entry in Routes. */

SELECT DISTINCT o.Route_ID
FROM Orders o
LEFT JOIN Routes r ON o.Route_ID = r.Route_ID
WHERE r.Route_ID IS NULL;

-- Adding Route_ID foreign key in orders table to route table 
ALTER TABLE orders
ADD CONSTRAINT fk_route
FOREIGN KEY (Route_ID)
REFERENCES routes(Route_ID)
ON UPDATE CASCADE
ON DELETE SET NULL;

SHOW CREATE TABLE orders;

-- Task 3: Route Optimization Insights
/*For each route, calculate:
○ Average delivery time (in days).
○ Average traffic delay.
○ Distance-to-time efficiency ratio: Distance_KM / Average_Travel_Time_Min. */

select o.Route_ID,
    ROUND(AVG(DATEDIFF(Actual_Delivery_Date, Expected_Delivery_Date)), 2) AS Avg_Delivery_Time, 
	ROUND(AVG(Traffic_Delay_Min), 2) AS Avg_Traffic_DelayInMin,
    ROUND((Distance_KM / Average_Travel_Time_Min), 2) AS DistToTime_Eff_Ratio
from orders o
JOIN routes r on o.Route_ID = r.Route_ID
Group by o.Route_ID;

-- Identify 3 routes with the worst efficiency ratio.
SELECT 
    *,
    ROUND(Distance_KM / Average_Travel_Time_Min,
            2) AS DistToTime_Eff_Ratio
FROM
    routes
ORDER BY DistToTime_Eff_Ratio
LIMIT 3;

--  Find routes with >20% delayed shipments.
select Route_ID, 
		Round(Avg(datediff(Actual_Delivery_Date, Expected_Delivery_Date)), 2) as Delay_Days,
        Round(Avg(datediff(Expected_Delivery_Date, Order_Date)), 2) as Expected_Del_Dur,
        Round(Avg(datediff(Actual_Delivery_Date, Expected_Delivery_Date))/
			nullif(Avg(datediff(Expected_Delivery_Date, Order_Date)), 0)*100, 2) as Delay_Perc
from orders
group by Route_ID
Having Delay_Perc > 20;

-- Recommend potential routes for optimization.
select o.Route_ID, r.Start_Location, r.End_Location,
Round(Avg(datediff(o.Actual_Delivery_Date, o.Expected_Delivery_Date)), 2) as Avg_Delay_Days,
Round(Avg(datediff(o.Expected_Delivery_Date, o.Order_Date)), 2) as Avg_Expected_Dur,
Round(Avg(datediff(o.Actual_Delivery_Date, o.Expected_Delivery_Date))/
	nullif(Avg(datediff(o.Expected_Delivery_Date, o.Order_Date)), 0)*100, 2) as Avg_Delay_Perc
from orders o
join routes r 
on o.Route_ID = r.Route_ID
group by o.Route_ID 
order by Avg_Delay_Perc DESC;

-- Task 4: Warehouse Performance
-- Find the top 3 warehouses with the highest average processing time.
select Warehouse_ID, Round(Avg(Processing_Time_Min),2) as Avg_Processing_Time 
from warehouses 
group by Warehouse_ID 
order by Avg_Processing_Time DESC
Limit 3;

-- assigning warehouse_id foreign key constraint to orders table
alter table orders
add constraint fk_warehouse
foreign key (Warehouse_ID)
references warehouses(Warehouse_ID)
on update cascade
on delete set null;

--  Calculate total vs. delayed shipments for each warehouse.
select Warehouse_ID, count(*) as Total_shipments
from orders
group by Warehouse_ID;

select Warehouse_ID, count(*) as Delayed_shipments
from orders 
where Delivery_Status = 'Delayed'
group by Warehouse_ID
order by Warehouse_ID;

--  Calculate total vs. delayed shipments for each warehouse.
select Warehouse_ID,
	count(*) as total_Shipments,
    SUM(case when Delivery_status = 'Delayed' then 1 else 0 end) as delayed_shipments
from orders
group by Warehouse_ID
order by delayed_shipments DESC;

-- Use CTEs to find bottleneck warehouses where processing time > global average.
with Warehouse_GTH_GlobalAvg as
	(
    select Warehouse_ID, Processing_Time_Min
	from warehouses 
	where Processing_Time_Min > (
				select avg(Processing_Time_Min) 
				from warehouses
                )
	)
select * from Warehouse_GTH_GlobalAvg;

--  Rank warehouses based on on-time delivery percentage.
select Warehouse_ID, 
		ROUND(
			(SUM(Case when Delivery_Status = 'On Time'  then 1 else 0 end)/COUNT(*))*100, 2) 
            as OnTime_Delverd_Perc,
        dense_rank() over (
			order by ROUND((SUM(Case when Delivery_Status = 'On Time'  then 1 else 0 end)/COUNT(*))*100, 2) DESC) 
            as rnk
from orders
group by Warehouse_ID;

-- Task 5: Delivery Agent Performance
-- Rank agents (per route) by on-time delivery percentage
select Agent_ID, Route_ID, On_Time_Percentage,
dense_rank() over (partition by Route_ID order by On_Time_Percentage DESC) as rnk
from deliveryagents;

-- Find agents with on-time % < 80%.
select Agent_ID, Route_ID, On_Time_Percentage 
from deliveryagents
where On_Time_Percentage < 80 
order by On_Time_Percentage;

-- Compare average speed of top 5 vs bottom 5 agents using subqueries.
select (select Round(Avg(Avg_Speed_KM_HR), 2)
from (select Avg_Speed_KM_HR from deliveryagents
order by Avg_Speed_KM_HR desc
limit 5) as Top5) as Top5_AvgSpeed, 
(select Round(Avg(Avg_Speed_KM_HR), 2)
from (select Avg_Speed_KM_HR from deliveryagents
order by Avg_Speed_KM_HR
limit 5) as Bottom5) as Bottom5_AvgSpeed ; 

-- Task 6: Shipment Tracking Analytics
--  For each order, list the last checkpoint and time.
SELECT Order_ID, Checkpoint, Checkpoint_Time
FROM (
    SELECT 
        Order_ID,
        Checkpoint,
        Checkpoint_Time,
        ROW_NUMBER() OVER (
        PARTITION BY Order_ID 
        ORDER BY CAST(SUBSTRING_INDEX(Checkpoint, ' ', -1) AS UNSIGNED) DESC
        ) AS rn
    FROM shipmenttrackingtable
) ranked
WHERE rn = 1;

-- Find the most common delay reasons (excluding None).
select Delay_Reason, Count(Delay_Reason) as mostComon_DelayReasons from shipmenttrackingtable
where Delay_Reason <> "None"
group by Delay_Reason
order by mostComon_DelayReasons DESC;

-- Identify orders with >2 delayed checkpoints
select Order_ID, count(Checkpoint) as delayd_Checkpoints
from shipmenttrackingtable
where Delay_Reason <> "None"
group by Order_ID
having count(Checkpoint) > 2;

-- Task 7: Advanced KPI Reporting
-- Calculate KPIs using SQL queries: Average Delivery Delay per Region (Start_Location).
select r.Route_ID, r.Start_Location, 
	ROUND(AVG(datediff(o.Actual_Delivery_Date, o.Expected_Delivery_Date)), 2) as Avg_DeliveryDely_Per_Region
from orders o
join routes r
on o.Route_ID = r.Route_ID
Group by r.Route_ID, r.Start_Location
order by Avg_DeliveryDely_Per_Region DESC;

-- Calculate KPIs using SQL queries: On-Time Delivery % = (Total On-Time Deliveries / Total Deliveries) * 100.
select 
	ROUND(
		((select count(*) from orders where Delivery_Status = 'On Time')/(select count(*) from orders))*100, 2
        ) as OnTime_del_Perc;

-- Calculate KPIs using SQL queries: Average Traffic Delay per Route.
select Route_ID, Start_Location, End_Location, ROUND(Avg(Traffic_Delay_Min), 2) as Avg_TrafficDelay_Per_Route
from routes
group by Route_ID, Start_Location, End_Location
order by Avg_TrafficDelay_Per_Route DESC;