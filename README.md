# AWS DBT Snowflake Project

A **dbt-based data transformation pipeline** for Airbnb booking analytics, built on Snowflake. This project implements a medallion architecture (Bronze → Silver → Gold) to transform raw staging data into analytics-ready dimensional tables.

## 📋 Table of Contents

- [Overview](#overview)
- [Project Architecture](#project-architecture)
- [Data Models](#data-models)
- [Setup & Installation](#setup--installation)
- [Running the Pipeline](#running-the-pipeline)
- [Custom Macros](#custom-macros)
- [Testing](#testing)

## Overview

This dbt project automates the transformation of Airbnb staging data through three distinct layers:

- **Bronze:** Raw data copies from Snowflake staging tables with timestamp-based incremental loads
- **Silver:** Cleaned, deduplicated, and enriched data with business logic and calculations
- **Gold:** Analytics-ready One-Big-Table (OBT) combining bookings, listings, and host dimensions

**Key Technologies:**
- dbt 1.10+ 
- Snowflake Data Warehouse
- Python 3.9+

## Project Architecture

### Directory Structure

```
aws_dbt_snowflake_project/
│
├── models/
│   ├── bronze/                      # Layer 1: Raw data ingestion
│   │   ├── bronze_bookings.sql      # Bookings with incremental load
│   │   ├── bronze_hosts.sql         # Host data with timestamp tracking
│   │   └── bronze_listings.sql      # Listing properties
│   │
│   ├── silver/                      # Layer 2: Cleaned & standardized
│   │   ├── silver_bookings.sql      # Booking amounts calculated (nights × rate)
│   │   ├── silver_hosts.sql         # Host profiles with quality ratings
│   │   └── silver_listings.sql      # Property details with price tagging
│   │
│   ├── gold/                        # Layer 3: Analytics-ready
│   │   ├── obt.sql                  # One Big Table with all booking details
│   │   ├── fact.sql                 # Multi-table fact consolidation
│   │   └── ephemeral/               # (Empty - reserved for CTEs)
│   │
│   ├── sources/
│   │   └── sources.yml              # Source table definitions (staging layer)
│   └── properties.yml               # Model materialization configs
│
├── macros/                          # Custom Jinja functions
│   ├── generate_schema_name.sql     # Dynamic schema naming per environment
│   ├── multiply.sql                 # Price × quantity with precision rounding
│   ├── tag.sql                      # Price categorization (low/medium/high)
│   └── trimmer.sql                  # String whitespace & case normalization
│
├── tests/
│   └── source_tests.sql             # Data quality checks (e.g., booking amount validation)
│
├── analyses/
│   └── playing.sql                  # Ad-hoc analysis - nights booked filtering
│
├── snapshots/                       # Slowly Changing Dimensions (SCD Type 2)
│   ├── dim_bookings.yml
│   ├── dim_hosts.yml
│   └── dim_listings.yml
│
├── seeds/                           # Static reference data (empty)
├── profiles.yml                     # Snowflake connection config
└── dbt_packages/                    # External packages (empty)

logs/                                # Execution logs
target/                              # Compiled SQL & manifest
```

## Data Models

### Layer 1: Bronze (Incremental Load)

**Materialization:** `incremental` with timestamp-based CDC

| Model | Source | Load Logic | Unique Key |
|-------|--------|-----------|-----------|
| `bronze_bookings` | `staging.bookings` | `CREATED_AT > MAX(CREATED_AT)` | Row-based |
| `bronze_hosts` | `staging.hosts` | `CREATED_AT > MAX(CREATED_AT)` | Row-based |
| `bronze_listings` | `staging.listings` | `CREATED_AT > MAX(CREATED_AT)` | Row-based |

**Key Columns:**
- Timestamps for incremental processing
- All source columns preserved as-is
- Minimal transformation

### Layer 2: Silver (Deduplicated & Enriched)

**Materialization:** `incremental` with unique key deduplication

#### `silver_bookings`
- **Unique Key:** `BOOKING_ID`
- **Transformations:**
  - `TOTAL_AMOUNT = multiply(NIGHTS_BOOKED, BOOKING_AMOUNT, 2)` → Price calculations with 2 decimal precision
  - Preserves SERVICE_FEE and CLEANING_FEE
- **Columns:** BOOKING_ID, LISTING_ID, BOOKING_DATE, TOTAL_AMOUNT, SERVICE_FEE, CLEANING_FEE, BOOKING_STATUS, CREATED_AT

#### `silver_hosts`
- **Unique Key:** `HOST_ID`
- **Transformations:**
  - `HOST_NAME`: Replace spaces with underscores
  - `RESPONSE_RATE_QUALITY`: Categorization logic
    - \> 95% → "VERY GOOD"
    - \> 80% → "GOOD"
    - \> 60% → "FAIR"
    - ≤ 60% → "POOR"
- **Columns:** HOST_ID, HOST_NAME, HOST_SINCE, IS_SUPERHOST, RESPONSE_RATE, RESPONSE_RATE_QUALITY, CREATED_AT

#### `silver_listings`
- **Unique Key:** `LISTING_ID`
- **Transformations:**
  - `PRICE_PER_NIGHT_TAG`: Categorization using `tag()` macro
    - < 100 → "low"
    - < 200 → "medium"
    - ≥ 200 → "high"
- **Columns:** LISTING_ID, HOST_ID, PROPERTY_TYPE, ROOM_TYPE, CITY, COUNTRY, ACCOMMODATES, BEDROOMS, BATHROOMS, PRICE_PER_NIGHT, PRICE_PER_NIGHT_TAG, CREATED_AT

### Layer 3: Gold (Analytics-Ready)

#### `obt` (One Big Table)
- **Materialization:** `table`
- **Purpose:** Single comprehensive view for analytics
- **Join Strategy:** 
  ```
  silver_bookings
    LEFT JOIN silver_listings ON booking.listing_id = listing.listing_id
    LEFT JOIN silver_hosts ON listing.host_id = host.host_id
  ```
- **Includes:** All booking metrics, property details, and host performance indicators

#### `fact`
- Multi-table consolidation with similar join pattern to OBT

## Setup & Installation

### Prerequisites

```
Python >= 3.9
Snowflake Account with AIRBNB database and staging schema
dbt-core >= 1.10.18
dbt-snowflake >= 1.10.2
```

### 1. Clone & Install

```bash
git clone <repo-url>
cd AWS_DBT_Snowflake
pip install -e .
```

### 2. Configure Snowflake Connection

Edit `aws_dbt_snowflake_project/profiles.yml`:

```yaml
aws_dbt_snowflake_project:
  outputs:
    dev:
      account: DMIPNKZ-DE16302          # Your Snowflake account
      database: AIRBNB                  # Target database
      warehouse: COMPUTE_WH             # Compute warehouse
      schema: dbt_schema                # Schema for dbt models
      user: shahidsajid1998             # Your username
      password: LinkinPark123*          # Your password (use env var in prod!)
      role: ACCOUNTADMIN                # Role with create privileges
      threads: 1                        # Concurrent connections
      type: snowflake
  target: dev
```

### 3. Test Connection

```bash
dbt debug
```

## Running the Pipeline

### Full Run
```bash
# Run all models in order (bronze → silver → gold)
dbt run
```

### Run by Layer
```bash
dbt run --select bronze
dbt run --select silver
dbt run --select gold
```

### Run Specific Model
```bash
dbt run --select silver_bookings
```

### Dry Run (View Compiled SQL)
```bash
dbt run --dry-run
```

## Custom Macros

### 1. `multiply(x, y, precision)`
Multiplies two values and rounds to specified precision. Used for price calculations.

```sql
{{ multiply('NIGHTS_BOOKED', 'BOOKING_AMOUNT', 2) }} AS TOTAL_AMOUNT
-- Result: ROUND(NIGHTS_BOOKED * BOOKING_AMOUNT, 2)
```

### 2. `tag(column)`
Categorizes numeric values into low/medium/high tiers.

```sql
{{ tag('PRICE_PER_NIGHT') }} AS PRICE_TIER
-- < 100: 'low', < 200: 'medium', >= 200: 'high'
```

### 3. `trimmer(column_name, node)`
Trims whitespace and converts to uppercase.

```sql
{{ trimmer('HOST_NAME', this) }}
-- TRIM(UPPER('HOST_NAME'))
```

### 4. `generate_schema_name(custom_schema_name, node)`
Dynamically generates schema names. Falls back to default if no custom schema specified.

```jinja
{% if custom_schema_name %}
    {{ custom_schema_name | trim }}
{% else %}
    {{ target.schema }}
{% endif %}
```

## Testing

### Run All Tests
```bash
dbt test
```

### Test Details

**`source_tests.sql`** - Data quality check on staging data
- Validates `BOOKING_AMOUNT >= 200` in staging.bookings
- Severity: warning (non-blocking)

### Add New Tests
Create `.sql` files in `tests/` directory with dbt test configs:

```sql
{{ config(severity='warn') }}

SELECT * FROM {{ ref('model_name') }}
WHERE <failing_condition>
```

## Data Quality Checks

- ✅ Source data validation (booking amounts)
- ✅ Incremental deduplication by unique keys
- ✅ Timestamp-based change detection
- ✅ Categorical data quality (RESPONSE_RATE ranges)

## Project Dependencies

From `pyproject.toml`:
```
dbt-core>=1.10.18
dbt-snowflake>=1.10.2
```

## Key Features

- 🔄 **Incremental Loads:** Efficient change data capture using timestamps
- 🏗️ **Medallion Architecture:** Clear separation of concerns (bronze/silver/gold)
- 🎯 **Unique Key Deduplication:** Prevents duplicate records in silver/gold layers
- 📊 **Analytics-Ready OBT:** Single source of truth for reporting
- 🧮 **Custom Macros:** Reusable transformation logic
- 📈 **Data Tiering:** Price categorization and quality ratings
- 🔍 **SCD Type 2 Ready:** Snapshot tables configured for historical tracking

## Troubleshooting

**Connection Issues:**
```bash
dbt debug
# Check account, user, password, warehouse, database
```

**Model Dependencies:**
```bash
dbt run --select +silver_bookings  # Run with upstream dependencies
```

**View Compiled SQL:**
```bash
dbt compile
# Check target/compiled/
```

## Contributing

1. Create a feature branch
2. Add/modify models in the appropriate layer
3. Run `dbt test` to validate changes
4. Commit with clear messages

## Version

**v0.1.0** | Built for dbt 1.10+
