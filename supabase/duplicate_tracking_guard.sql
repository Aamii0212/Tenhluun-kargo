-- Тэнхлүүн Карго: трак кодын нэгдсэн давхардлын хамгаалалт
-- Өгөгдөл устгахгүй. Хуучин мөрүүдийг зөвхөн шалгана; цаашдын INSERT/UPDATE-г хамгаална.

CREATE OR REPLACE FUNCTION public.cargo_guard_unique_tracking_code()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_code text;
  v_id text;
  v_phone text;
  v_pre_count integer := 0;
  v_exists boolean := false;
BEGIN
  v_code := upper(regexp_replace(btrim(coalesce(NEW.tracking_code, '')), '[[:space:]]+', '', 'g'));
  IF v_code = '' THEN
    RAISE EXCEPTION 'Трак код хоосон байж болохгүй.' USING ERRCODE = '23514';
  END IF;
  NEW.tracking_code := v_code;
  v_id := coalesce(to_jsonb(NEW)->>'id', '');
  v_phone := regexp_replace(coalesce(to_jsonb(NEW)->>'customer_phone', ''), '[^0-9]', '', 'g');

  -- Ижил кодын зэрэгцээ хүсэлтүүдийг дараалалд оруулна.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_code, 0));

  IF TG_TABLE_NAME = 'customer_pre_registrations' THEN
    SELECT EXISTS (
      SELECT 1 FROM public.parcels p
      WHERE upper(regexp_replace(btrim(coalesce(p.tracking_code, '')), '[[:space:]]+', '', 'g')) = v_code
    ) INTO v_exists;
    IF v_exists THEN
      RAISE EXCEPTION 'Энэ трак код ачаанд аль хэдийн бүртгэгдсэн байна: %', v_code USING ERRCODE = '23505';
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.customer_pre_registrations r
      WHERE upper(regexp_replace(btrim(coalesce(r.tracking_code, '')), '[[:space:]]+', '', 'g')) = v_code
        AND r.id::text <> v_id
    ) INTO v_exists;
    IF v_exists THEN
      RAISE EXCEPTION 'Энэ трак код урьдчилсан бүртгэлд аль хэдийн байна: %', v_code USING ERRCODE = '23505';
    END IF;

  ELSIF TG_TABLE_NAME = 'parcels' THEN
    SELECT EXISTS (
      SELECT 1 FROM public.parcels p
      WHERE upper(regexp_replace(btrim(coalesce(p.tracking_code, '')), '[[:space:]]+', '', 'g')) = v_code
        AND p.id::text <> v_id
    ) INTO v_exists;
    IF v_exists THEN
      RAISE EXCEPTION 'Энэ трак код ачааны жагсаалтад аль хэдийн байна: %', v_code USING ERRCODE = '23505';
    END IF;

    -- Нэг ижил код, ижил утасны урьдчилсан бүртгэлийг ачаа болгохыг зөвшөөрнө.
    SELECT count(*), min(regexp_replace(coalesce(r.customer_phone, ''), '[^0-9]', '', 'g'))
      INTO v_pre_count, v_phone
    FROM public.customer_pre_registrations r
    WHERE upper(regexp_replace(btrim(coalesce(r.tracking_code, '')), '[[:space:]]+', '', 'g')) = v_code;

    IF v_pre_count > 1 THEN
      RAISE EXCEPTION 'Энэ трак код урьдчилсан бүртгэлд давхар байна. Эхлээд шалгана уу: %', v_code USING ERRCODE = '23505';
    ELSIF v_pre_count = 1 AND v_phone IS DISTINCT FROM regexp_replace(coalesce(NEW.customer_phone, ''), '[^0-9]', '', 'g') THEN
      RAISE EXCEPTION 'Энэ трак код өөр хэрэглэгчийн урьдчилсан бүртгэлтэй байна: %', v_code USING ERRCODE = '23505';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- Өмнөх хувилбаруудын trigger-үүдийг цэвэрлэж нэг дүрэмд шилжүүлнэ.
DROP TRIGGER IF EXISTS parcels_prevent_duplicate_tracking_code ON public.parcels;
DROP TRIGGER IF EXISTS cargo_unique_tracking_parcels ON public.parcels;
DROP TRIGGER IF EXISTS pre_registrations_prevent_duplicate_tracking_code ON public.customer_pre_registrations;
DROP TRIGGER IF EXISTS cargo_unique_tracking_pre_reg ON public.customer_pre_registrations;

CREATE TRIGGER cargo_unique_tracking_parcels
BEFORE INSERT OR UPDATE OF tracking_code ON public.parcels
FOR EACH ROW EXECUTE FUNCTION public.cargo_guard_unique_tracking_code();

CREATE TRIGGER cargo_unique_tracking_pre_reg
BEFORE INSERT OR UPDATE OF tracking_code ON public.customer_pre_registrations
FOR EACH ROW EXECUTE FUNCTION public.cargo_guard_unique_tracking_code();

NOTIFY pgrst, 'reload schema';
