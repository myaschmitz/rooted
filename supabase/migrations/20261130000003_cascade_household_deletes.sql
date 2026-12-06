-- Deleting a household deletes everything in it.
--
-- household_members (and through it household_member_devices) and
-- activity_log already cascaded, but plants, events, plant_photos,
-- plant_notes and tags didn't. So deleting a household that still had any
-- of those failed with a foreign-key error and rolled back. Make those
-- cascade too. plant_tags rows go with their plants and tags, which already
-- cascade.
--
-- Only admins can delete a household (policy "Admins delete their
-- household"). Cascaded deletes run as the table owner, so row-level
-- security doesn't stop them partway.
--
-- Storage isn't covered: photo files stay in the plant-photos bucket, and
-- once the plants are gone the storage policies no longer let anyone in the
-- household remove them. HouseholdService.deleteHousehold() deletes the
-- household's photo files before deleting the household.
--
-- The events constraint keeps its old care_events_* name.

ALTER TABLE public.plants
    DROP CONSTRAINT IF EXISTS plants_household_id_fkey,
    ADD CONSTRAINT plants_household_id_fkey
        FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;

ALTER TABLE public.events
    DROP CONSTRAINT IF EXISTS care_events_household_id_fkey,
    ADD CONSTRAINT care_events_household_id_fkey
        FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;

ALTER TABLE public.plant_photos
    DROP CONSTRAINT IF EXISTS plant_photos_household_id_fkey,
    ADD CONSTRAINT plant_photos_household_id_fkey
        FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;

ALTER TABLE public.plant_notes
    DROP CONSTRAINT IF EXISTS plant_notes_household_id_fkey,
    ADD CONSTRAINT plant_notes_household_id_fkey
        FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;

ALTER TABLE public.tags
    DROP CONSTRAINT IF EXISTS tags_household_id_fkey,
    ADD CONSTRAINT tags_household_id_fkey
        FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;
