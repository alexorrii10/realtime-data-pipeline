select s.n, g.n from (select count(*) n from {{ ref('silver_reservations') }} where not is_deleted) s, (select count(*) n from {{ ref('fct_reservations') }}) g where s.n <> g.n
