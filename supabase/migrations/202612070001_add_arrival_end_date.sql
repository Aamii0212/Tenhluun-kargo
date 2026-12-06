-- Тэнхлүүн Карго: ачааны ирсэн огнооны интервал
-- Supabase SQL Editor дээр нэг удаа ажиллуулна.
ALTER TABLE public.parcels
ADD COLUMN IF NOT EXISTS arrival_end_date date;

-- Өмнө нь бүртгэсэн ачааны дуусах огноог эхлэх огноотой нь адил болгоно.
UPDATE public.parcels
SET arrival_end_date = arrival_date
WHERE arrival_end_date IS NULL
  AND arrival_date IS NOT NULL;
