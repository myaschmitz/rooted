-- Drop leftovers from before the many-to-many tags restructure and
-- row-level security. Nothing in the app uses them.
--
-- plant_tags_old held tags before they moved to tags + plant_tags. It was
-- empty on prod when this was written; dev had 9 test rows from one
-- household, which are discarded. Its policies, trigger and indexes go with
-- it.
--
-- The functions were household helpers from before the private.* helpers
-- that the policies use now.
-- migrate_existing_data_to_household still refers to care_events, which no
-- longer exists.
--
-- Plain DROP (no CASCADE), so this fails instead of silently removing
-- anything that still depends on these objects.

DROP TABLE IF EXISTS public.plant_tags_old;

DROP FUNCTION IF EXISTS public.generate_household_code();
DROP FUNCTION IF EXISTS public.get_user_household_id(UUID);
DROP FUNCTION IF EXISTS public.is_household_admin(TEXT, UUID);
DROP FUNCTION IF EXISTS public.is_household_member(TEXT, UUID);
DROP FUNCTION IF EXISTS public.migrate_existing_data_to_household(TEXT);
