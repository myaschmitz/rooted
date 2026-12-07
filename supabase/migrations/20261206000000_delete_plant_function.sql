-- Delete a plant in one transaction.
--
-- PlantService.deletePlant used to make separate requests: re-parent the
-- plant's propagated children, delete the plant, then write the activity
-- entry. A failure between them left the data half-changed (children moved
-- but the plant still there, or the plant gone with no activity entry).
-- public.delete_plant() does all of the database work in one call, so it
-- either all happens or none of it does.
--
-- What the delete takes with it (foreign keys from the baseline and
-- 20261130000001):
--   * events.plant_id, plant_photos.plant_id, plant_notes.plant_id and
--     plant_tags.plant_id are ON DELETE CASCADE, so the plant's own events,
--     photo rows, notes and tag links go with it.
--   * events.parent_plant_id / events.child_plant_id are ON DELETE SET NULL:
--     propagate events on other plants keep their history but lose the link.
--   * plants.parent_plant_id is ON DELETE SET NULL. That would orphan the
--     plant's propagated children, so they are first moved up to the plant's
--     own parent, as the app did before.
--
-- Photo files in storage are not touched here: storage can't join a Postgres
-- transaction, and the storage policies only let a household delete a file
-- while its plant still exists. The app removes the files first and then
-- calls this function (see PlantService.deletePlant).
--
-- SECURITY INVOKER: every statement runs as the caller, under the same
-- row-level security policies as the app's direct queries, so this function
-- can't do anything the caller couldn't already do one request at a time.
-- The explicit membership check on top gives a clear error instead of a
-- silent no-op when the device isn't in the household it asked for.
--
-- Returns true if the plant was deleted, false if this household has no such
-- plant (already deleted, or never there). Another household's plant looks
-- the same as a missing one.

CREATE OR REPLACE FUNCTION public.delete_plant(p_plant_id UUID, p_household_id TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_plant public.plants%ROWTYPE;
    v_user_name TEXT;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
    END IF;

    IF p_household_id IS NULL
       OR p_household_id NOT IN (SELECT private.my_household_ids()) THEN
        RAISE EXCEPTION 'Not a member of this household' USING ERRCODE = '42501';
    END IF;

    -- Lock the plant so nobody adds a child or photo to it while it's being
    -- deleted.
    SELECT * INTO v_plant
    FROM public.plants
    WHERE id = p_plant_id
      AND household_id = p_household_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN false;
    END IF;

    -- Keep the propagation tree intact: children move up to their
    -- grandparent (or become roots).
    UPDATE public.plants
    SET parent_plant_id = v_plant.parent_plant_id
    WHERE parent_plant_id = p_plant_id
      AND household_id = p_household_id;

    DELETE FROM public.plants
    WHERE id = p_plant_id
      AND household_id = p_household_id;

    SELECT m.user_name INTO v_user_name
    FROM public.household_member_devices d
    JOIN public.household_members m ON m.id = d.member_id
    WHERE d.auth_user_id = auth.uid()
      AND m.household_id = p_household_id
    ORDER BY m.joined_at
    LIMIT 1;

    INSERT INTO public.activity_log (household_id, user_name, action, plant_name, details)
    VALUES (
        p_household_id,
        v_user_name,
        'deleted plant',
        COALESCE(NULLIF(v_plant.name, ''), v_plant.type),
        jsonb_build_object(
            'plant_id', v_plant.id,
            'plant_type', v_plant.type,
            'location', v_plant.location
        )
    );

    RETURN true;
END;
$$;

ALTER FUNCTION public.delete_plant(UUID, TEXT) OWNER TO postgres;

-- New functions in public are executable by anon through the default
-- privileges, so take that away explicitly.
REVOKE ALL ON FUNCTION public.delete_plant(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_plant(UUID, TEXT) TO authenticated, service_role;
