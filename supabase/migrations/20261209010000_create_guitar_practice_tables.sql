-- Guitar practice progress management tables for Pillar #37 monitoring.
-- Idempotent migration: creates guitar_practice_sessions and guitar_practice_goals with strict owner-only RLS.

CREATE TABLE IF NOT EXISTS public.guitar_practice_sessions (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  practiced_on date NOT NULL,
  duration_minutes integer NOT NULL CHECK (duration_minutes > 0 AND duration_minutes <= 600),
  bpm integer NOT NULL DEFAULT 80 CHECK (bpm >= 30 AND bpm <= 300),
  song_title text NOT NULL DEFAULT '',
  focus_area text NOT NULL DEFAULT 'metronome',
  preset text NOT NULL DEFAULT 'acoustic_fingerpicking',
  completed_drills text[] NOT NULL DEFAULT '{}',
  notes text,
  recording_id uuid REFERENCES public.guitar_recordings(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_guitar_practice_sessions_user_date
  ON public.guitar_practice_sessions (user_id, practiced_on DESC, created_at DESC);

ALTER TABLE public.guitar_practice_sessions ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'guitar_practice_sessions'
      AND policyname = 'guitar_practice_sessions_owner_all'
  ) THEN
    CREATE POLICY "guitar_practice_sessions_owner_all"
      ON public.guitar_practice_sessions FOR ALL
      USING (auth.uid() = user_id)
      WITH CHECK (auth.uid() = user_id);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.guitar_practice_goals (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  daily_target_minutes integer NOT NULL DEFAULT 15 CHECK (daily_target_minutes >= 1 AND daily_target_minutes <= 360),
  weekly_target_days integer NOT NULL DEFAULT 5 CHECK (weekly_target_days >= 1 AND weekly_target_days <= 7),
  current_song_title text NOT NULL DEFAULT '',
  target_bpm integer NOT NULL DEFAULT 100 CHECK (target_bpm >= 30 AND target_bpm <= 300),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.guitar_practice_goals ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'guitar_practice_goals'
      AND policyname = 'guitar_practice_goals_owner_all'
  ) THEN
    CREATE POLICY "guitar_practice_goals_owner_all"
      ON public.guitar_practice_goals FOR ALL
      USING (auth.uid() = user_id)
      WITH CHECK (auth.uid() = user_id);
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.update_guitar_practice_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guitar_practice_sessions_updated_at ON public.guitar_practice_sessions;
CREATE TRIGGER guitar_practice_sessions_updated_at
  BEFORE UPDATE ON public.guitar_practice_sessions
  FOR EACH ROW EXECUTE FUNCTION public.update_guitar_practice_updated_at();

DROP TRIGGER IF EXISTS guitar_practice_goals_updated_at ON public.guitar_practice_goals;
CREATE TRIGGER guitar_practice_goals_updated_at
  BEFORE UPDATE ON public.guitar_practice_goals
  FOR EACH ROW EXECUTE FUNCTION public.update_guitar_practice_updated_at();

COMMENT ON TABLE public.guitar_practice_sessions IS 'ギター練習時間・BPM・重点ドリル・課題曲の日次進捗ログ';
COMMENT ON TABLE public.guitar_practice_goals IS 'ギター練習の日次・週次目標および課題曲・目標BPM設定';
