select id as customer_id, segment, created_at as customer_since from {{ ref('silver_customers') }} where not is_deleted
