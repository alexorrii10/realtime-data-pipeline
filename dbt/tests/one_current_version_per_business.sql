select business_id from {{ ref('dim_business') }} group by business_id having count_if(is_current) > 1
