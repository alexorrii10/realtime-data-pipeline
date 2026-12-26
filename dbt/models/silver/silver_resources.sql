{{ config(materialized='incremental', incremental_strategy='merge', unique_key='id', on_schema_change='append_new_columns') }}
{{ last_state('resources', ['id', 'business_id', 'name', 'slot_minutes']) }}
