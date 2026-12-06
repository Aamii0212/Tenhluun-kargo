-- Нэр, дугааргүй ачааг хэрэглэгч талд ажилтны бүртгэлтэй ижил parcels хүснэгтээс хайх RPC.
-- Нууцлал: утас, хэрэглэгчийн нэр зэрэг хувийн мэдээллийг буцаахгүй.
DROP FUNCTION IF EXISTS public.lookup_anonymous_parcel(text);

CREATE FUNCTION public.lookup_anonymous_parcel(p_tracking_code text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $function$
  SELECT jsonb_build_object(
    'tracking_code', p.tracking_code,
    'parcel_status', p.parcel_status,
    'status', p.status,
    'price_mnt', p.price_mnt,
    'weight_kg', p.weight_kg,
    'volume_m3', p.volume_m3,
    'arrival_date', p.arrival_date
  )
  FROM public.parcels AS p
  WHERE upper(regexp_replace(coalesce(p.tracking_code, ''), '[[:space:]]', '', 'g'))
        = upper(regexp_replace(coalesce(p_tracking_code, ''), '[[:space:]]', '', 'g'))
    AND nullif(btrim(coalesce(p.customer_phone, '')), '') IS NULL
  ORDER BY p.created_at DESC NULLS LAST
  LIMIT 1;
$function$;

REVOKE ALL ON FUNCTION public.lookup_anonymous_parcel(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.lookup_anonymous_parcel(text) TO anon, authenticated;
