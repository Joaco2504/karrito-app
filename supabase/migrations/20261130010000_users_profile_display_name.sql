-- Agrega display_name opcional a karrito.users_profile para identificar
-- cuentas locales/anónimas (con nombre o apodo elegido en el onboarding)
-- y perfiles vinculados dentro del panel karrito_admin.

ALTER TABLE karrito.users_profile
  ADD COLUMN IF NOT EXISTS display_name text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'users_profile_display_name_length_chk'
      AND conrelid = 'karrito.users_profile'::regclass
  ) THEN
    ALTER TABLE karrito.users_profile
      ADD CONSTRAINT users_profile_display_name_length_chk
      CHECK (
        display_name IS NULL
        OR char_length(btrim(display_name)) BETWEEN 1 AND 60
      );
  END IF;
END;
$$;

COMMENT ON COLUMN karrito.users_profile.display_name IS
  'Nombre o apodo elegido por la persona (obligatorio al continuar sin Google) para identificar su cuenta local o vinculada.';
