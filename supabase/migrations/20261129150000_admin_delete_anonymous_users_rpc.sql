-- Panel admin (karrito_admin): funciones RPC protegidas para contar y eliminar
-- usuarios anónimos huérfanos o inactivos tanto en karrito.* como en auth.users.
-- Validan en servidor (PostgreSQL) que:
--   1. Quien invoca esté autenticado y figure en karrito.admin_users.
--   2. Cada cuenta objetivo sea efectivamente anónima (sin correo ni proveedor
--      externo en auth.identities) y nunca sea administradora.

CREATE OR REPLACE FUNCTION karrito.admin_delete_anonymous_user(
  p_target_user_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = karrito, auth, public
AS $$
DECLARE
  v_caller_uid uuid := auth.uid();
  v_caller_email text;
  v_auth_exists boolean := false;
  v_auth_is_anon boolean := false;
  v_auth_email text;
  v_has_external_identity boolean := false;
  v_profile_exists boolean := false;
  v_profile_email text;
BEGIN
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'Acceso denegado: sesión no autenticada.'
      USING ERRCODE = '42501';
  END IF;

  SELECT lower(btrim(email))
    INTO v_caller_email
    FROM auth.users
   WHERE id = v_caller_uid;

  IF v_caller_email IS NULL OR v_caller_email = '' OR NOT EXISTS (
    SELECT 1
      FROM karrito.admin_users a
     WHERE lower(btrim(a.email)) = v_caller_email
  ) THEN
    RAISE EXCEPTION 'Acceso denegado: solo administradores autorizados.'
      USING ERRCODE = '42501';
  END IF;

  IF p_target_user_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de usuario inválido.'
      USING ERRCODE = 'P0001';
  END IF;

  IF p_target_user_id = v_caller_uid THEN
    RAISE EXCEPTION 'No podés eliminar tu propia cuenta administradora.'
      USING ERRCODE = 'P0001';
  END IF;

  SELECT true, COALESCE(u.is_anonymous, false), u.email
    INTO v_auth_exists, v_auth_is_anon, v_auth_email
    FROM auth.users u
   WHERE u.id = p_target_user_id;

  SELECT true, p.email
    INTO v_profile_exists, v_profile_email
    FROM karrito.users_profile p
   WHERE p.id = p_target_user_id;

  IF NOT COALESCE(v_auth_exists, false) AND NOT COALESCE(v_profile_exists, false) THEN
    RAISE EXCEPTION 'La cuenta indicada ya no existe.'
      USING ERRCODE = 'P0001';
  END IF;

  IF COALESCE(v_auth_exists, false) THEN
    SELECT EXISTS (
      SELECT 1
        FROM auth.identities i
       WHERE i.user_id = p_target_user_id
         AND lower(COALESCE(i.provider, '')) <> 'anonymous'
    )
      INTO v_has_external_identity;

    IF NOT v_auth_is_anon
       OR (v_auth_email IS NOT NULL AND btrim(v_auth_email) <> '')
       OR v_has_external_identity THEN
      RAISE EXCEPTION 'Solo se pueden eliminar cuentas anónimas sin vincular con Google.'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_profile_email IS NOT NULL AND btrim(v_profile_email) <> '' THEN
    RAISE EXCEPTION 'Solo se pueden eliminar cuentas anónimas sin correo vinculado.'
      USING ERRCODE = 'P0001';
  END IF;

  -- Eliminar datos asociados sin dueño y el perfil en schema karrito.
  DELETE FROM karrito.list_members WHERE user_id = p_target_user_id;
  DELETE FROM karrito.list_items
   WHERE list_id IN (
     SELECT id FROM karrito.shopping_lists WHERE owner_id = p_target_user_id
   );
  DELETE FROM karrito.shopping_lists WHERE owner_id = p_target_user_id;
  DELETE FROM karrito.aisle_preferences WHERE user_id = p_target_user_id;
  DELETE FROM karrito.learned_items WHERE user_id = p_target_user_id;
  DELETE FROM karrito.users_profile WHERE id = p_target_user_id;

  -- Eliminar también el registro en Supabase Auth.
  DELETE FROM auth.users WHERE id = p_target_user_id;

  RETURN jsonb_build_object(
    'deleted', true,
    'user_id', p_target_user_id
  );
END;
$$;

CREATE OR REPLACE FUNCTION karrito.admin_count_inactive_anonymous_users(
  p_inactive_days integer DEFAULT 7,
  p_include_empty_orphans boolean DEFAULT true
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = karrito, auth, public
AS $$
DECLARE
  v_caller_uid uuid := auth.uid();
  v_caller_email text;
  v_days integer := GREATEST(0, LEAST(COALESCE(p_inactive_days, 7), 3650));
  v_count integer := 0;
BEGIN
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'Acceso denegado: sesión no autenticada.'
      USING ERRCODE = '42501';
  END IF;

  SELECT lower(btrim(email))
    INTO v_caller_email
    FROM auth.users
   WHERE id = v_caller_uid;

  IF v_caller_email IS NULL OR v_caller_email = '' OR NOT EXISTS (
    SELECT 1
      FROM karrito.admin_users a
     WHERE lower(btrim(a.email)) = v_caller_email
  ) THEN
    RAISE EXCEPTION 'Acceso denegado: solo administradores autorizados.'
      USING ERRCODE = '42501';
  END IF;

  SELECT count(*)::integer
    INTO v_count
    FROM karrito.users_profile p
    LEFT JOIN auth.users u ON u.id = p.id
   WHERE p.id <> v_caller_uid
     AND (p.email IS NULL OR btrim(p.email) = '')
     AND p.plan_tier = 'free'
     AND (
       u.id IS NULL
       OR (
         COALESCE(u.is_anonymous, false) = true
         AND (u.email IS NULL OR btrim(u.email) = '')
         AND NOT EXISTS (
           SELECT 1
             FROM auth.identities i
            WHERE i.user_id = u.id
              AND lower(COALESCE(i.provider, '')) <> 'anonymous'
         )
       )
     )
     AND NOT EXISTS (
       SELECT 1
         FROM karrito.shopping_lists sl
         JOIN karrito.list_members lm ON lm.list_id = sl.id
        WHERE sl.owner_id = p.id
          AND lm.user_id <> p.id
     )
     AND (
       GREATEST(
         COALESCE(p.updated_at, p.created_at),
         COALESCE(u.last_sign_in_at, u.created_at, p.created_at),
         COALESCE(
           (SELECT max(sl.updated_at) FROM karrito.shopping_lists sl WHERE sl.owner_id = p.id),
           p.created_at
         )
       ) < (now() - make_interval(days => v_days))
       OR (
         COALESCE(p_include_empty_orphans, true) = true
         AND p.created_at < (now() - interval '15 minutes')
         AND COALESCE(p.daily_ai_count, 0) = 0
         AND NOT EXISTS (
           SELECT 1
             FROM karrito.shopping_lists sl
             JOIN karrito.list_items li ON li.list_id = sl.id
            WHERE sl.owner_id = p.id
         )
       )
     );

  RETURN COALESCE(v_count, 0);
END;
$$;

CREATE OR REPLACE FUNCTION karrito.admin_purge_inactive_anonymous_users(
  p_inactive_days integer DEFAULT 7,
  p_include_empty_orphans boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = karrito, auth, public
AS $$
DECLARE
  v_caller_uid uuid := auth.uid();
  v_caller_email text;
  v_days integer := GREATEST(0, LEAST(COALESCE(p_inactive_days, 7), 3650));
  v_target_ids uuid[];
  v_deleted_count integer := 0;
BEGIN
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'Acceso denegado: sesión no autenticada.'
      USING ERRCODE = '42501';
  END IF;

  SELECT lower(btrim(email))
    INTO v_caller_email
    FROM auth.users
   WHERE id = v_caller_uid;

  IF v_caller_email IS NULL OR v_caller_email = '' OR NOT EXISTS (
    SELECT 1
      FROM karrito.admin_users a
     WHERE lower(btrim(a.email)) = v_caller_email
  ) THEN
    RAISE EXCEPTION 'Acceso denegado: solo administradores autorizados.'
      USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(array_agg(p.id), ARRAY[]::uuid[])
    INTO v_target_ids
    FROM karrito.users_profile p
    LEFT JOIN auth.users u ON u.id = p.id
   WHERE p.id <> v_caller_uid
     AND (p.email IS NULL OR btrim(p.email) = '')
     AND p.plan_tier = 'free'
     AND (
       u.id IS NULL
       OR (
         COALESCE(u.is_anonymous, false) = true
         AND (u.email IS NULL OR btrim(u.email) = '')
         AND NOT EXISTS (
           SELECT 1
             FROM auth.identities i
            WHERE i.user_id = u.id
              AND lower(COALESCE(i.provider, '')) <> 'anonymous'
         )
       )
     )
     AND NOT EXISTS (
       SELECT 1
         FROM karrito.shopping_lists sl
         JOIN karrito.list_members lm ON lm.list_id = sl.id
        WHERE sl.owner_id = p.id
          AND lm.user_id <> p.id
     )
     AND (
       GREATEST(
         COALESCE(p.updated_at, p.created_at),
         COALESCE(u.last_sign_in_at, u.created_at, p.created_at),
         COALESCE(
           (SELECT max(sl.updated_at) FROM karrito.shopping_lists sl WHERE sl.owner_id = p.id),
           p.created_at
         )
       ) < (now() - make_interval(days => v_days))
       OR (
         COALESCE(p_include_empty_orphans, true) = true
         AND p.created_at < (now() - interval '15 minutes')
         AND COALESCE(p.daily_ai_count, 0) = 0
         AND NOT EXISTS (
           SELECT 1
             FROM karrito.shopping_lists sl
             JOIN karrito.list_items li ON li.list_id = sl.id
            WHERE sl.owner_id = p.id
         )
       )
     );

  v_deleted_count := COALESCE(array_length(v_target_ids, 1), 0);

  IF v_deleted_count > 0 THEN
    DELETE FROM karrito.list_members WHERE user_id = ANY(v_target_ids);
    DELETE FROM karrito.list_items
     WHERE list_id IN (
       SELECT id FROM karrito.shopping_lists WHERE owner_id = ANY(v_target_ids)
     );
    DELETE FROM karrito.shopping_lists WHERE owner_id = ANY(v_target_ids);
    DELETE FROM karrito.aisle_preferences WHERE user_id = ANY(v_target_ids);
    DELETE FROM karrito.learned_items WHERE user_id = ANY(v_target_ids);
    DELETE FROM karrito.users_profile WHERE id = ANY(v_target_ids);
    DELETE FROM auth.users WHERE id = ANY(v_target_ids);
  END IF;

  RETURN jsonb_build_object(
    'deleted_count', v_deleted_count,
    'deleted_ids', to_jsonb(v_target_ids)
  );
END;
$$;

REVOKE ALL ON FUNCTION karrito.admin_delete_anonymous_user(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION karrito.admin_count_inactive_anonymous_users(integer, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION karrito.admin_purge_inactive_anonymous_users(integer, boolean) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION karrito.admin_delete_anonymous_user(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION karrito.admin_count_inactive_anonymous_users(integer, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION karrito.admin_purge_inactive_anonymous_users(integer, boolean) TO authenticated;
