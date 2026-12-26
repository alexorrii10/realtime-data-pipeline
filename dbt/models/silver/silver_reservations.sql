{{ config(materialized='incremental', incremental_strategy='merge', unique_key='id', on_schema_change='append_new_columns') }}
{{ last_state('reservations', ['id', 'business_id', 'resource_id', 'customer_id', 'starts_at', 'ends_at', 'status', 'price_cents', 'created_at', 'cancelled_at', 'updated_at']) }}
