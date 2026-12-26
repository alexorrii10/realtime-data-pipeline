select reservation_id from {{ ref('fct_reservations') }} where price_cents < 0 or minutes <= 0 or (status = 'cancelled' and cancelled_at is null)
