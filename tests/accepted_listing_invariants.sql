select source_system_code, source_listing_id, provider_instrument_id
from {{ ref('int_listing_observations') }}
where source_listing_id is null
   or provider_instrument_id is null
   or canonical_trading_currency_code is null
   or record_disposition <> 'accepted'
