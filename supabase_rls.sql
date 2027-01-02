-- Seeder.play — Hardened Supabase Row Level Security (RLS) Policies
-- Apply this in Supabase SQL Editor AFTER setting SUPABASE_SERVICE_ROLE_KEY in Vercel env vars.

-- 1. Enable RLS across all Seeder tables (deny by default when no policy matches)
ALTER TABLE IF EXISTS public.seeder_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.seeder_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.seeder_device_bindings ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.seeder_login_challenges ENABLE ROW LEVEL SECURITY;

-- Force RLS even for table owners (service_role still bypasses RLS as intended for trusted backend)
ALTER TABLE IF EXISTS public.seeder_users FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.seeder_sessions FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.seeder_device_bindings FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.seeder_login_challenges FORCE ROW LEVEL SECURITY;

-- 2. Drop any legacy permissive policies
DO $$
DECLARE
  pol RECORD;
BEGIN
  FOR pol IN
    SELECT schemaname, tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN (
        'seeder_users',
        'seeder_sessions',
        'seeder_device_bindings',
        'seeder_login_challenges'
      )
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I', pol.policyname, pol.schemaname, pol.tablename);
  END LOOP;
END $$;

-- 3. Ownership helper matching Seeder canonical IDs (`google:<email>`, `phone:<phone>`, `uid:<uid>`)
CREATE OR REPLACE FUNCTION public.seeder_owns_record(record_user_id text)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  SELECT
    auth.role() = 'service_role'
    OR (
      auth.role() = 'authenticated'
      AND record_user_id IS NOT NULL
      AND (
        record_user_id = ('uid:' || auth.uid()::text)
        OR record_user_id = auth.uid()::text
        OR (
          NULLIF(lower(trim(auth.jwt() ->> 'email')), '') IS NOT NULL
          AND record_user_id = ('google:' || lower(trim(auth.jwt() ->> 'email')))
        )
        OR (
          NULLIF(trim(auth.jwt() ->> 'phone'), '') IS NOT NULL
          AND record_user_id = ('phone:' || trim(auth.jwt() ->> 'phone'))
        )
      )
    );
$$;

-- 4. seeder_users policies (strict user isolation; anon denied)
CREATE POLICY seeder_users_select_own ON public.seeder_users
  FOR SELECT TO authenticated
  USING (public.seeder_owns_record(id));

CREATE POLICY seeder_users_insert_own ON public.seeder_users
  FOR INSERT TO authenticated
  WITH CHECK (public.seeder_owns_record(id) AND length(trim(id)) > 3);

CREATE POLICY seeder_users_update_own ON public.seeder_users
  FOR UPDATE TO authenticated
  USING (public.seeder_owns_record(id))
  WITH CHECK (public.seeder_owns_record(id));

CREATE POLICY seeder_users_delete_own ON public.seeder_users
  FOR DELETE TO authenticated
  USING (public.seeder_owns_record(id));

-- 5. seeder_sessions policies (strict ownership + valid status)
CREATE POLICY seeder_sessions_select_own ON public.seeder_sessions
  FOR SELECT TO authenticated
  USING (public.seeder_owns_record(user_id));

CREATE POLICY seeder_sessions_insert_own ON public.seeder_sessions
  FOR INSERT TO authenticated
  WITH CHECK (
    public.seeder_owns_record(user_id)
    AND status IN ('active', 'revoked')
  );

CREATE POLICY seeder_sessions_update_own ON public.seeder_sessions
  FOR UPDATE TO authenticated
  USING (public.seeder_owns_record(user_id))
  WITH CHECK (
    public.seeder_owns_record(user_id)
    AND status IN ('active', 'revoked')
  );

CREATE POLICY seeder_sessions_delete_own ON public.seeder_sessions
  FOR DELETE TO authenticated
  USING (public.seeder_owns_record(user_id));

-- 6. seeder_device_bindings policies (owner-only binding reads/writes)
CREATE POLICY seeder_bindings_select_own ON public.seeder_device_bindings
  FOR SELECT TO authenticated
  USING (public.seeder_owns_record(user_id));

CREATE POLICY seeder_bindings_insert_own ON public.seeder_device_bindings
  FOR INSERT TO authenticated
  WITH CHECK (public.seeder_owns_record(user_id) AND length(trim(device_id)) > 3);

CREATE POLICY seeder_bindings_update_own ON public.seeder_device_bindings
  FOR UPDATE TO authenticated
  USING (public.seeder_owns_record(user_id))
  WITH CHECK (public.seeder_owns_record(user_id));

CREATE POLICY seeder_bindings_delete_own ON public.seeder_device_bindings
  FOR DELETE TO authenticated
  USING (public.seeder_owns_record(user_id));

-- 7. seeder_login_challenges policies (backend service_role verifies 6-digit codes; owner can approve/deny)
CREATE POLICY seeder_challenges_select_own ON public.seeder_login_challenges
  FOR SELECT TO authenticated
  USING (public.seeder_owns_record(user_id));

CREATE POLICY seeder_challenges_update_own ON public.seeder_login_challenges
  FOR UPDATE TO authenticated
  USING (public.seeder_owns_record(user_id) AND status = 'pending')
  WITH CHECK (
    public.seeder_owns_record(user_id)
    AND status IN ('approved', 'denied', 'expired')
  );
