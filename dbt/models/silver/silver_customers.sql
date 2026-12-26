{{ config(materialized='incremental', incremental_strategy='merge', unique_key='id', on_schema_change='append_new_columns') }}
{{ last_state('customers', ['id', 'segment', 'created_at']) }}
