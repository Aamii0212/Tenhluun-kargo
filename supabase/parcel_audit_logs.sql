-- Тэнхлүүн Карго: ачааны үйлдлийн аудитын бүртгэл
-- Supabase Dashboard → SQL Editor дээр ADMIN эрхээр нэг удаа ажиллуулна.
-- Одоо байгаа parcels өгөгдөл, customer/employee UI болон эрхийн тохиргоог өөрчлөхгүй.
-- Ажилласны дараах INSERT / UPDATE / DELETE үйлдлийг автоматаар бүртгэнэ.

CREATE TABLE IF NOT EXISTS public.parcel_audit_logs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  parcel_id uuid,
  branch_id uuid,
  tracking_code text,
  action text NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
  actor_id uuid,
  actor_email text,
  actor_role text,
  changed_fields text[] NOT NULL DEFAULT '{}',
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS parcel_audit_logs_created_at_idx
  ON public.parcel_audit_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS parcel_audit_logs_branch_created_idx
  ON public.parcel_audit_logs (branch_id, created_at DESC);
CREATE INDEX IF NOT EXISTS parcel_audit_logs_parcel_created_idx
  ON public.parcel_audit_logs (parcel_id, created_at DESC);

ALTER TABLE public.parcel_audit_logs ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.parcel_audit_logs FROM anon, authenticated;
GRANT SELECT ON TABLE public.parcel_audit_logs TO authenticated;

DROP POLICY IF EXISTS parcel_audit_logs_admin_read ON public.parcel_audit_logs;
CREATE POLICY parcel_audit_logs_admin_read
ON public.parcel_audit_logs
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'admin'
  )
);

CREATE OR REPLACE FUNCTION public.cargo_log_parcel_audit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_actor_id uuid := auth.uid();
  v_actor_email text := nullif(auth.jwt() ->> 'email', '');
  v_actor_role text;
  v_before jsonb;
  v_after jsonb;
  v_changed text[] := '{}';
  v_parcel_id uuid;
  v_branch_id uuid;
  v_tracking_code text;
BEGIN
  IF v_actor_id IS NOT NULL THEN
    SELECT p.role
      INTO v_actor_role
    FROM public.profiles p
    WHERE p.id = v_actor_id;
  END IF;

  IF TG_OP = 'INSERT' THEN
    v_after := to_jsonb(NEW);
    v_parcel_id := NEW.id;
    v_branch_id := NEW.branch_id;
    v_tracking_code := NEW.tracking_code;
  ELSIF TG_OP = 'DELETE' THEN
    v_before := to_jsonb(OLD);
    v_parcel_id := OLD.id;
    v_branch_id := OLD.branch_id;
    v_tracking_code := OLD.tracking_code;
  ELSE
    v_before := to_jsonb(OLD);
    v_after := to_jsonb(NEW);

    IF v_before IS NOT DISTINCT FROM v_after THEN
      RETURN NEW;
    END IF;

    SELECT coalesce(array_agg(keys.key ORDER BY keys.key), '{}')
      INTO v_changed
    FROM (
      SELECT coalesce(old_row.key, new_row.key) AS key,
             old_row.value AS old_value,
             new_row.value AS new_value
      FROM jsonb_each(v_before) AS old_row
      FULL JOIN jsonb_each(v_after) AS new_row USING (key)
    ) AS keys
    WHERE keys.old_value IS DISTINCT FROM keys.new_value;

    v_parcel_id := NEW.id;
    v_branch_id := NEW.branch_id;
    v_tracking_code := NEW.tracking_code;
  END IF;

  IF TG_OP <> 'UPDATE' THEN
    v_changed := ARRAY(
      SELECT k
      FROM jsonb_object_keys(coalesce(v_after, v_before)) AS item(k)
      ORDER BY k
    );
  END IF;

  INSERT INTO public.parcel_audit_logs (
    parcel_id,
    branch_id,
    tracking_code,
    action,
    actor_id,
    actor_email,
    actor_role,
    changed_fields,
    before_data,
    after_data
  )
  VALUES (
    v_parcel_id,
    v_branch_id,
    v_tracking_code,
    TG_OP,
    v_actor_id,
    v_actor_email,
    coalesce(v_actor_role, CASE WHEN v_actor_id IS NULL THEN 'system' ELSE 'unknown' END),
    coalesce(v_changed, '{}'),
    v_before,
    v_after
  );

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS parcels_audit_log_trigger ON public.parcels;
CREATE TRIGGER parcels_audit_log_trigger
AFTER INSERT OR UPDATE OR DELETE ON public.parcels
FOR EACH ROW
EXECUTE FUNCTION public.cargo_log_parcel_audit();

COMMENT ON TABLE public.parcel_audit_logs IS
  'Append-only audit history for parcel INSERT, UPDATE and DELETE operations. Admin read access only.';

NOTIFY pgrst, 'reload schema';
