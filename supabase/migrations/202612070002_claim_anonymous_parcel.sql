-- Нэр, дугааргүй ачааг эзэмшигчийн хэрэглэгчийн бүртгэлтэй холбох.
-- Шинэ parcels мөр үүсгэхгүй: өмнө нь ажилтны оруулсан мөрийн customer_phone/customer_name-г холбоно.
CREATE OR REPLACE FUNCTION public.claim_anonymous_parcel(
  p_tracking_code text,
  p_phone text,
  p_name text,
  p_description text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_code text;
  v_phone text;
  v_profile_name text;
  v_parcel public.parcels%ROWTYPE;
BEGIN
  v_code := upper(regexp_replace(btrim(coalesce(p_tracking_code, '')), '[[:space:]]+', '', 'g'));
  v_phone := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');

  IF v_code = '' THEN
    RAISE EXCEPTION 'Трак кодоо оруулна уу.';
  END IF;
  IF length(v_phone) <> 8 THEN
    RAISE EXCEPTION 'Утасны дугаар 8 оронтой байх ёстой.';
  END IF;

  -- Аппын одоогийн хэрэглэгчийн профайлтай нэр/утсыг тулгана.
  SELECT cp.customer_name INTO v_profile_name
  FROM public.customer_profiles cp
  WHERE cp.phone = v_phone;

  IF v_profile_name IS NULL THEN
    RAISE EXCEPTION 'Хэрэглэгчийн бүртгэл олдсонгүй. Дахин нэвтэрнэ үү.';
  END IF;
  IF lower(btrim(v_profile_name)) <> lower(btrim(coalesce(p_name, ''))) THEN
    RAISE EXCEPTION 'Хэрэглэгчийн нэр таарахгүй байна. Дахин нэвтэрнэ үү.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_code, 0));

  SELECT p.* INTO v_parcel
  FROM public.parcels p
  WHERE upper(regexp_replace(btrim(coalesce(p.tracking_code, '')), '[[:space:]]+', '', 'g')) = v_code
  ORDER BY p.created_at DESC NULLS LAST
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('claimed', false);
  END IF;

  IF nullif(regexp_replace(coalesce(v_parcel.customer_phone, ''), '[^0-9]', '', 'g'), '') IS NOT NULL THEN
    IF regexp_replace(coalesce(v_parcel.customer_phone, ''), '[^0-9]', '', 'g') = v_phone THEN
      RETURN jsonb_build_object('claimed', true, 'already_linked', true);
    END IF;
    RAISE EXCEPTION 'Энэ трак код өөр хэрэглэгчийн дугаарт бүртгэлтэй байна.';
  END IF;

  UPDATE public.parcels
  SET customer_phone = v_phone,
      customer_name = v_profile_name,
      description = coalesce(nullif(btrim(coalesce(p_description, '')), ''), description),
      updated_at = now()
  WHERE id = v_parcel.id
  RETURNING * INTO v_parcel;

  RETURN jsonb_build_object(
    'claimed', true,
    'already_linked', false,
    'tracking_code', v_parcel.tracking_code,
    'parcel_status', v_parcel.parcel_status,
    'status', v_parcel.status,
    'price_mnt', v_parcel.price_mnt
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_anonymous_parcel(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.claim_anonymous_parcel(text, text, text, text) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
