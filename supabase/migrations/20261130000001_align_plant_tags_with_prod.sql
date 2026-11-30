-- Make dev's tag tables match prod, and tighten access to plant_tags_old.
--
-- The baseline (20261130000000) is a dump of dev, which differed from prod in
-- two places:
--
-- 1. On prod, plant_tags' foreign keys to plants and tags are ON DELETE
--    CASCADE. On dev they weren't, so deleting a tag that was still on a
--    plant (TagService.deleteTag), or a plant that still had tags, failed with
--    a foreign-key error. Recreate both with CASCADE. On prod this replaces
--    them with identical constraints.
--
-- 2. Dev had an extra policy on the unused legacy plant_tags_old table that
--    prod doesn't have. Drop it, and revoke anon's grants on that table on
--    both projects, since the app never reads it.
--
-- Safe to run on both projects.

ALTER TABLE public.plant_tags
    DROP CONSTRAINT IF EXISTS plant_tags_junction_plant_id_fkey,
    DROP CONSTRAINT IF EXISTS plant_tags_junction_tag_id_fkey,
    ADD CONSTRAINT plant_tags_junction_plant_id_fkey
        FOREIGN KEY (plant_id) REFERENCES public.plants(id) ON DELETE CASCADE,
    ADD CONSTRAINT plant_tags_junction_tag_id_fkey
        FOREIGN KEY (tag_id) REFERENCES public.tags(id) ON DELETE CASCADE;

DROP POLICY IF EXISTS "Allow all operations on plant_tags" ON public.plant_tags_old;

REVOKE ALL ON TABLE public.plant_tags_old FROM anon;
