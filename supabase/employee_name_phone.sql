-- Ажилтны нэр, утсыг салбарын эрхийн мөрөнд хадгална.
ALTER TABLE public.employee_branch_access
  ADD COLUMN IF NOT EXISTS employee_name text,
  ADD COLUMN IF NOT EXISTS employee_phone text;

CREATE INDEX IF NOT EXISTS employee_branch_access_employee_name_idx
  ON public.employee_branch_access (employee_name);

CREATE INDEX IF NOT EXISTS employee_branch_access_employee_phone_idx
  ON public.employee_branch_access (employee_phone);

NOTIFY pgrst, 'reload schema';
