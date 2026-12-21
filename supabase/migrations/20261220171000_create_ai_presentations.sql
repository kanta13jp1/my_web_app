CREATE TABLE IF NOT EXISTS public.ai_presentations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  topic text NOT NULL,
  slide_count integer NOT NULL DEFAULT 5 CHECK (slide_count BETWEEN 1 AND 50),
  content text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ai_presentations_user_created_at
  ON public.ai_presentations (user_id, created_at DESC);

ALTER TABLE public.ai_presentations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own ai presentations" ON public.ai_presentations;
CREATE POLICY "Users can view own ai presentations"
  ON public.ai_presentations
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can insert own ai presentations" ON public.ai_presentations;
CREATE POLICY "Users can insert own ai presentations"
  ON public.ai_presentations
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can delete own ai presentations" ON public.ai_presentations;
CREATE POLICY "Users can delete own ai presentations"
  ON public.ai_presentations
  FOR DELETE
  TO authenticated
  USING (auth.uid() = user_id);
