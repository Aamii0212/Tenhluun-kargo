-- Тэнхлүүн Карго: ажилтны нэрийг хүлээлгэн өгөлтөд ашиглах
-- Supabase SQL Editor дээр нэг удаа ажиллуулна.
ALTER TABLE public.employee_branch_access
  ADD COLUMN IF NOT EXISTS employee_name text;

CREATE INDEX IF NOT EXISTS employee_branch_access_employee_name_idx
  ON public.employee_branch_access (employee_name);

NOTIFY pgrst, 'reload schema';
