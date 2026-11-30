-- Baseline: the whole Rooted database schema, as it is on the live projects.
--
-- Until this file, the live databases were partly built by hand in the
-- dashboard (households, household_members, activity_log and the base
-- plants/events/plant_photos/plant_notes/tags/plant_tags tables), so the old
-- migrations couldn't rebuild them. This file replaces those 16 migrations
-- (20240901000000 .. 20261130000000; see git history) with a schema-only dump
-- of the dev project (lnquamjykwnpqtzjehcr) taken on 2026-11-29 with
-- `supabase db dump`, plus the storage policies and the plant-photos bucket.
--
-- It takes the version of the last old migration, so the live projects, which
-- already have that version recorded, treat it as applied. The other 15 old
-- versions must be marked reverted on each project once; see
-- "Development and deployment" in TECHNICAL.md.
--
-- The schema is captured as it is, not as it should be. Known oddities kept
-- on purpose (changing them needs its own migration):
--   * Foreign keys to households from plants, events, plant_photos,
--     plant_notes, tags and plant_tags_old have no ON DELETE CASCADE, and
--     plant_tags' foreign keys to plants and tags don't cascade either.
--   * Leftovers from before row-level security: the plant_tags_old table
--     and the functions
--     generate_household_code, get_user_household_id,
--     public.is_household_admin, is_household_member and
--     migrate_existing_data_to_household.
--   * The events table's constraints and indexes still carry care_events_*
--     names from before it was renamed.
--
-- Prod (bdkqunnyucxmrfprbxfh), dumped the same day, differs from dev (and so
-- from this file) in two places only:
--   * plant_tags_junction_plant_id_fkey and plant_tags_junction_tag_id_fkey
--     are ON DELETE CASCADE on prod. On dev, deleting a tag or plant that has
--     plant_tags rows fails with a foreign-key error.
--   * Dev has an extra policy on the legacy plant_tags_old table that prod
--     doesn't have.
-- Storage policies, the plant-photos bucket and the realtime publication are
-- the same on both.
--
-- Supabase-managed setup (auth, storage tables, the supabase_realtime
-- publication itself, extensions schema) comes from the platform; this file
-- only adds the app's objects to it.

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

CREATE SCHEMA IF NOT EXISTS "private";

ALTER SCHEMA "private" OWNER TO "postgres";

COMMENT ON SCHEMA "public" IS 'standard public schema';

CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";

CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";

CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";

CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";

CREATE OR REPLACE FUNCTION "private"."is_household_admin"("p_household_id" "text") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.household_member_devices d
        JOIN public.household_members m ON m.id = d.member_id
        WHERE d.auth_user_id = auth.uid()
          AND m.household_id = p_household_id
          AND m.role = 'admin'
    );
$$;

ALTER FUNCTION "private"."is_household_admin"("p_household_id" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "private"."link_device"("p_member_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
    END IF;

    DELETE FROM public.household_member_devices
    WHERE auth_user_id = v_uid
      AND member_id <> p_member_id;

    INSERT INTO public.household_member_devices (auth_user_id, member_id)
    VALUES (v_uid, p_member_id)
    ON CONFLICT DO NOTHING;
END;
$$;

ALTER FUNCTION "private"."link_device"("p_member_id" "uuid") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "private"."my_household_ids"() RETURNS SETOF "text"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT m.household_id
    FROM public.household_member_devices d
    JOIN public.household_members m ON m.id = d.member_id
    WHERE d.auth_user_id = auth.uid();
$$;

ALTER FUNCTION "private"."my_household_ids"() OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "private"."my_member_ids"() RETURNS SETOF "uuid"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT d.member_id
    FROM public.household_member_devices d
    WHERE d.auth_user_id = auth.uid();
$$;

ALTER FUNCTION "private"."my_member_ids"() OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "private"."new_household_code"() RETURNS "text"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_alphabet CONSTANT TEXT := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    v_bytes BYTEA;
    v_code TEXT;
BEGIN
    LOOP
        v_bytes := uuid_send(gen_random_uuid());
        v_code := 'H';
        FOR i IN 0..6 LOOP
            v_code := v_code || substr(
                v_alphabet,
                (get_byte(v_bytes, i) % length(v_alphabet)) + 1,
                1
            );
        END LOOP;
        EXIT WHEN NOT EXISTS (
            SELECT 1 FROM public.households
            WHERE id = v_code OR join_code = v_code
        );
    END LOOP;
    RETURN v_code;
END;
$$;

ALTER FUNCTION "private"."new_household_code"() OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "private"."photo_object_household"("p_name" "text") RETURNS "text"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT p.household_id
    FROM public.plants p
    WHERE p_name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_'
      AND p.id = left(p_name, 36)::UUID;
$$;

ALTER FUNCTION "private"."photo_object_household"("p_name" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."claim_household_membership"("p_household_id" "text", "p_user_name" "text") RETURNS TABLE("user_name" "text", "role" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
#variable_conflict use_variable
DECLARE
    v_member public.household_members%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
    END IF;

    SELECT * INTO v_member
    FROM public.household_members m
    WHERE m.household_id = p_household_id
      AND lower(m.user_name) = lower(trim(p_user_name))
    ORDER BY m.joined_at
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    PERFORM private.link_device(v_member.id);

    RETURN QUERY SELECT v_member.user_name, v_member.role::TEXT;
END;
$$;

ALTER FUNCTION "public"."claim_household_membership"("p_household_id" "text", "p_user_name" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_household"("household_name" "text", "admin_user_name" "text", "admin_user_id" "text" DEFAULT NULL::"text") RETURNS TABLE("household_id" "text", "household_code" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
#variable_conflict use_variable
DECLARE
    v_code TEXT;
    v_member_id UUID;
    v_household_name TEXT := trim(household_name);
    v_user_name TEXT := trim(admin_user_name);
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
    END IF;
    IF v_household_name = '' OR v_user_name = '' THEN
        RAISE EXCEPTION 'Household name and your name are required' USING ERRCODE = '22023';
    END IF;

    v_code := private.new_household_code();

    INSERT INTO public.households (id, name, join_code)
    VALUES (v_code, v_household_name, v_code);

    INSERT INTO public.household_members (household_id, user_name, role)
    VALUES (v_code, v_user_name, 'admin')
    RETURNING id INTO v_member_id;

    PERFORM private.link_device(v_member_id);

    RETURN QUERY SELECT v_code, v_code;
END;
$$;

ALTER FUNCTION "public"."create_household"("household_name" "text", "admin_user_name" "text", "admin_user_id" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."generate_household_code"() RETURNS "text"
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    characters TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- Excludes I, O, 0, 1 for clarity
    code TEXT := '';
    i INTEGER;
    is_unique BOOLEAN := FALSE;
BEGIN
    WHILE NOT is_unique LOOP
        code := 'H';  -- All codes start with 'H'
        
        -- Generate 7 random characters
        FOR i IN 1..7 LOOP
            code := code || substr(characters, floor(random() * length(characters) + 1)::integer, 1);
        END LOOP;
        
        -- Check if code is unique
        SELECT NOT EXISTS(SELECT 1 FROM households WHERE id = code) INTO is_unique;
    END LOOP;
    
    RETURN code;
END;
$$;

ALTER FUNCTION "public"."generate_household_code"() OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_user_household_id"("target_user_id" "uuid" DEFAULT NULL::"uuid") RETURNS "text"
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
DECLARE
    user_household TEXT;
BEGIN
    -- For guest users (user_id is NULL), we can't determine household from user_id alone
    -- This function is mainly for future Supabase auth integration
    -- For now, application-level filtering is the safer approach
    
    SELECT household_id INTO user_household
    FROM household_members 
    WHERE user_id = COALESCE(target_user_id, auth.uid())
    LIMIT 1;
    
    RETURN user_household;
END;
$$;

ALTER FUNCTION "public"."get_user_household_id"("target_user_id" "uuid") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."is_household_admin"("target_household_id" "text", "target_user_id" "uuid" DEFAULT NULL::"uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
BEGIN
    RETURN EXISTS(
        SELECT 1 FROM household_members 
        WHERE household_id = target_household_id 
        AND (user_id = target_user_id OR user_id = auth.uid())
        AND role = 'admin'
    );
END;
$$;

ALTER FUNCTION "public"."is_household_admin"("target_household_id" "text", "target_user_id" "uuid") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."is_household_member"("target_household_id" "text", "target_user_id" "uuid" DEFAULT NULL::"uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
BEGIN
    RETURN EXISTS(
        SELECT 1 FROM household_members 
        WHERE household_id = target_household_id 
        AND (user_id = target_user_id OR user_id = auth.uid())
    );
END;
$$;

ALTER FUNCTION "public"."is_household_member"("target_household_id" "text", "target_user_id" "uuid") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."join_household"("household_code" "text", "member_user_name" "text", "member_user_id" "text" DEFAULT NULL::"text") RETURNS TABLE("success" boolean, "household_name" "text", "error_message" "text", "user_name" "text", "role" "text", "household_id" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
#variable_conflict use_variable
DECLARE
    v_code TEXT := upper(trim(household_code));
    v_user_name TEXT := trim(member_user_name);
    v_household public.households%ROWTYPE;
    v_member public.household_members%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
    END IF;
    IF v_user_name = '' THEN
        RETURN QUERY SELECT FALSE, NULL::TEXT, 'Please enter your name'::TEXT, NULL::TEXT, NULL::TEXT, NULL::TEXT;
        RETURN;
    END IF;

    SELECT * INTO v_household
    FROM public.households h
    WHERE h.join_code = v_code;

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, NULL::TEXT, 'Household code not found'::TEXT, NULL::TEXT, NULL::TEXT, NULL::TEXT;
        RETURN;
    END IF;

    SELECT * INTO v_member
    FROM public.household_members m
    WHERE m.household_id = v_household.id
      AND lower(m.user_name) = lower(v_user_name)
    ORDER BY m.joined_at
    LIMIT 1;

    IF NOT FOUND THEN
        INSERT INTO public.household_members (household_id, user_name, role)
        VALUES (v_household.id, v_user_name, 'member')
        RETURNING * INTO v_member;
    END IF;

    PERFORM private.link_device(v_member.id);

    RETURN QUERY SELECT TRUE, v_household.name, NULL::TEXT, v_member.user_name, v_member.role::TEXT, v_household.id;
END;
$$;

ALTER FUNCTION "public"."join_household"("household_code" "text", "member_user_name" "text", "member_user_id" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."migrate_existing_data_to_household"("target_household_id" "text") RETURNS "text"
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    plants_updated INTEGER;
    care_events_updated INTEGER;
    photos_updated INTEGER;
    notes_updated INTEGER;
BEGIN
    -- Verify household exists
    IF NOT EXISTS(SELECT 1 FROM households WHERE id = target_household_id) THEN
        RETURN 'ERROR: Household ' || target_household_id || ' does not exist';
    END IF;
    
    -- Update plants without household_id
    UPDATE plants 
    SET household_id = target_household_id 
    WHERE household_id IS NULL;
    GET DIAGNOSTICS plants_updated = ROW_COUNT;
    
    -- Update care_events without household_id
    UPDATE care_events 
    SET household_id = target_household_id 
    WHERE household_id IS NULL;
    GET DIAGNOSTICS care_events_updated = ROW_COUNT;
    
    -- Update plant_photos without household_id
    UPDATE plant_photos 
    SET household_id = target_household_id 
    WHERE household_id IS NULL;
    GET DIAGNOSTICS photos_updated = ROW_COUNT;
    
    -- Update plant_notes without household_id
    UPDATE plant_notes 
    SET household_id = target_household_id 
    WHERE household_id IS NULL;
    GET DIAGNOSTICS notes_updated = ROW_COUNT;
    
    RETURN format('Migration completed: %s plants, %s care events, %s photos, %s notes updated', 
                  plants_updated, care_events_updated, photos_updated, notes_updated);
END;
$$;

ALTER FUNCTION "public"."migrate_existing_data_to_household"("target_household_id" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."plants_guard_lineage"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    IF NEW.parent_plant_id IS NULL THEN
        RETURN NEW;
    END IF;

    IF NEW.parent_plant_id = NEW.id THEN
        RAISE EXCEPTION 'A plant cannot be its own parent (plant %)', NEW.id;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.plants p WHERE p.id = NEW.parent_plant_id
    ) THEN
        RAISE EXCEPTION 'Parent plant % does not exist', NEW.parent_plant_id;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.plants p
        WHERE p.id = NEW.parent_plant_id
          AND p.household_id IS NOT DISTINCT FROM NEW.household_id
    ) THEN
        RAISE EXCEPTION 'Parent plant % belongs to a different household',
            NEW.parent_plant_id;
    END IF;

    IF EXISTS (
        WITH RECURSIVE ancestors AS (
            SELECT p.id, p.parent_plant_id, 0 AS lvl
            FROM public.plants p
            WHERE p.id = NEW.parent_plant_id

            UNION ALL

            SELECT p.id, p.parent_plant_id, a.lvl + 1
            FROM public.plants p
            JOIN ancestors a ON p.id = a.parent_plant_id
            WHERE a.lvl < 100
        )
        SELECT 1 FROM ancestors WHERE id = NEW.id
    ) THEN
        RAISE EXCEPTION
            'Assigning plant % as a child of % would create a propagation cycle',
            NEW.id, NEW.parent_plant_id;
    END IF;

    RETURN NEW;
END;
$$;

ALTER FUNCTION "public"."plants_guard_lineage"() OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."regenerate_household_code"("p_household_id" "text") RETURNS "text"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_code TEXT;
BEGIN
    IF NOT private.is_household_admin(p_household_id) THEN
        RAISE EXCEPTION 'Admin access required' USING ERRCODE = '42501';
    END IF;

    v_code := private.new_household_code();

    UPDATE public.households
    SET join_code = v_code
    WHERE id = p_household_id;

    RETURN v_code;
END;
$$;

ALTER FUNCTION "public"."regenerate_household_code"("p_household_id" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_updated_at_column"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

ALTER FUNCTION "public"."update_updated_at_column"() OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."validate_household_code"("p_code" "text") RETURNS TABLE("valid" boolean, "household_name" "text")
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
#variable_conflict use_column
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
    END IF;

    RETURN QUERY
    SELECT TRUE, h.name
    FROM public.households h
    WHERE h.join_code = upper(trim(p_code));

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, NULL::TEXT;
    END IF;
END;
$$;

ALTER FUNCTION "public"."validate_household_code"("p_code" "text") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";

CREATE TABLE IF NOT EXISTS "public"."activity_log" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "household_id" "text" NOT NULL,
    "user_name" "text" NOT NULL,
    "action" "text" NOT NULL,
    "plant_name" "text",
    "details" "jsonb",
    "created_at" timestamp with time zone DEFAULT "now"()
);

ALTER TABLE "public"."activity_log" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."events" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "plant_id" "uuid" NOT NULL,
    "event_type" "text" NOT NULL,
    "date" timestamp with time zone NOT NULL,
    "notes" "text",
    "fertilizer_concentration" "text",
    "pest_severity" integer,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "household_id" "text" NOT NULL,
    "child_plant_id" "uuid",
    "parent_plant_id" "uuid",
    CONSTRAINT "care_events_pest_severity_check" CHECK ((("pest_severity" >= 1) AND ("pest_severity" <= 10))),
    CONSTRAINT "check_fertilizer_concentration" CHECK ((("fertilizer_concentration" IS NULL) OR ("fertilizer_concentration" = ANY (ARRAY['1/4'::"text", '1/2'::"text", '1x'::"text", '1.5x'::"text", '2x'::"text"])))),
    CONSTRAINT "events_event_type_check" CHECK (("event_type" = ANY (ARRAY['water'::"text", 'fertilize'::"text", 'fertigate'::"text", 'repot'::"text", 'prune'::"text", 'pest_spotted'::"text", 'insecticide_spray'::"text", 'new_leaf'::"text", 'relocation'::"text", 'new_roots_spotted'::"text", 'propagate'::"text", 'other'::"text"])))
);

ALTER TABLE "public"."events" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."household_member_devices" (
    "auth_user_id" "uuid" NOT NULL,
    "member_id" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);

ALTER TABLE "public"."household_member_devices" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."household_members" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "household_id" "text" NOT NULL,
    "user_id" "uuid",
    "user_name" "text" NOT NULL,
    "role" "text" DEFAULT 'member'::"text" NOT NULL,
    "joined_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "household_members_role_check" CHECK (("role" = ANY (ARRAY['admin'::"text", 'member'::"text"])))
);

ALTER TABLE "public"."household_members" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."households" (
    "id" "text" NOT NULL,
    "name" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "join_code" "text" NOT NULL
);

ALTER TABLE "public"."households" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."plant_notes" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "plant_id" "uuid" NOT NULL,
    "content" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "household_id" "text" NOT NULL
);

ALTER TABLE "public"."plant_notes" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."plant_photos" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "plant_id" "uuid" NOT NULL,
    "file_path" "text" NOT NULL,
    "caption" "text",
    "taken_at" timestamp with time zone NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "household_id" "text" NOT NULL,
    "thumbnail_path" "text",
    "event_id" "uuid"
);

ALTER TABLE "public"."plant_photos" OWNER TO "postgres";

COMMENT ON COLUMN "public"."plant_photos"."event_id" IS 'Optional reference to the care event this photo was taken for';

CREATE TABLE IF NOT EXISTS "public"."plant_tags" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "plant_id" "uuid" NOT NULL,
    "tag_id" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"()
);

ALTER TABLE "public"."plant_tags" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."plant_tags_old" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "plant_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "color" "text" NOT NULL,
    "household_id" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "check_color_hex_format" CHECK (("color" ~ '^#[0-9A-Fa-f]{6}$'::"text")),
    CONSTRAINT "check_tag_name_length" CHECK (("length"(TRIM(BOTH FROM "name")) <= 50)),
    CONSTRAINT "check_tag_name_not_empty" CHECK (("length"(TRIM(BOTH FROM "name")) > 0))
);

ALTER TABLE "public"."plant_tags_old" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."plants" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text",
    "type" "text" NOT NULL,
    "location" "text",
    "notes" "text",
    "thumbnail_photo_id" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "pinned" boolean DEFAULT false,
    "household_id" "text" NOT NULL,
    "archived" boolean DEFAULT false NOT NULL,
    "archived_at" timestamp with time zone,
    "parent_plant_id" "uuid",
    "propagated_at" timestamp with time zone,
    "propagation_method" "text",
    CONSTRAINT "plants_parent_not_self_check" CHECK ((("parent_plant_id" IS NULL) OR ("parent_plant_id" <> "id"))),
    CONSTRAINT "plants_propagation_method_check" CHECK ((("propagation_method" IS NULL) OR ("propagation_method" = ANY (ARRAY['cutting'::"text", 'division'::"text", 'offset'::"text", 'leaf'::"text", 'seed'::"text", 'air_layer'::"text", 'other'::"text"]))))
);

ALTER TABLE "public"."plants" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."tags" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "color" "text" NOT NULL,
    "household_id" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "check_color_hex_format" CHECK (("color" ~ '^#[0-9A-Fa-f]{6}$'::"text")),
    CONSTRAINT "check_tag_name_length" CHECK (("length"(TRIM(BOTH FROM "name")) <= 50)),
    CONSTRAINT "check_tag_name_not_empty" CHECK (("length"(TRIM(BOTH FROM "name")) > 0))
);

ALTER TABLE "public"."tags" OWNER TO "postgres";

ALTER TABLE ONLY "public"."activity_log"
    ADD CONSTRAINT "activity_log_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."events"
    ADD CONSTRAINT "care_events_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."household_member_devices"
    ADD CONSTRAINT "household_member_devices_pkey" PRIMARY KEY ("auth_user_id", "member_id");

ALTER TABLE ONLY "public"."household_members"
    ADD CONSTRAINT "household_members_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."households"
    ADD CONSTRAINT "households_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."plant_notes"
    ADD CONSTRAINT "plant_notes_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."plant_photos"
    ADD CONSTRAINT "plant_photos_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."plant_tags_old"
    ADD CONSTRAINT "plant_tags_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."plant_tags"
    ADD CONSTRAINT "plant_tags_pkey1" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."plant_tags"
    ADD CONSTRAINT "plant_tags_unique_assignment" UNIQUE ("plant_id", "tag_id");

ALTER TABLE ONLY "public"."plants"
    ADD CONSTRAINT "plants_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."tags"
    ADD CONSTRAINT "tags_pkey" PRIMARY KEY ("id");

CREATE UNIQUE INDEX "households_join_code_key" ON "public"."households" USING "btree" ("join_code");

CREATE INDEX "idx_activity_log_created_at" ON "public"."activity_log" USING "btree" ("created_at" DESC);

CREATE INDEX "idx_activity_log_household_id" ON "public"."activity_log" USING "btree" ("household_id");

CREATE INDEX "idx_care_events_household_id" ON "public"."events" USING "btree" ("household_id");

CREATE INDEX "idx_events_child_plant" ON "public"."events" USING "btree" ("child_plant_id") WHERE ("child_plant_id" IS NOT NULL);

CREATE INDEX "idx_events_date" ON "public"."events" USING "btree" ("date");

CREATE INDEX "idx_events_parent_plant" ON "public"."events" USING "btree" ("parent_plant_id") WHERE ("parent_plant_id" IS NOT NULL);

CREATE INDEX "idx_events_plant_id" ON "public"."events" USING "btree" ("plant_id");

CREATE INDEX "idx_household_member_devices_member_id" ON "public"."household_member_devices" USING "btree" ("member_id");

CREATE INDEX "idx_household_members_household_id" ON "public"."household_members" USING "btree" ("household_id");

CREATE INDEX "idx_household_members_household_lower_name" ON "public"."household_members" USING "btree" ("household_id", "lower"("user_name"));

CREATE INDEX "idx_household_members_user_id" ON "public"."household_members" USING "btree" ("user_id");

CREATE INDEX "idx_plant_notes_household_id" ON "public"."plant_notes" USING "btree" ("household_id");

CREATE INDEX "idx_plant_notes_plant_id" ON "public"."plant_notes" USING "btree" ("plant_id");

CREATE INDEX "idx_plant_photos_event_id" ON "public"."plant_photos" USING "btree" ("event_id");

COMMENT ON INDEX "public"."idx_plant_photos_event_id" IS 'Index for querying photos by event ID';

CREATE INDEX "idx_plant_photos_household_id" ON "public"."plant_photos" USING "btree" ("household_id");

CREATE INDEX "idx_plant_photos_plant_id" ON "public"."plant_photos" USING "btree" ("plant_id");

CREATE INDEX "idx_plant_tags_household_id" ON "public"."plant_tags_old" USING "btree" ("household_id");

CREATE INDEX "idx_plant_tags_name" ON "public"."plant_tags_old" USING "btree" ("name");

CREATE INDEX "idx_plant_tags_plant_id" ON "public"."plant_tags" USING "btree" ("plant_id");

CREATE INDEX "idx_plant_tags_tag_id" ON "public"."plant_tags" USING "btree" ("tag_id");

CREATE UNIQUE INDEX "idx_plant_tags_unique_name" ON "public"."plant_tags_old" USING "btree" ("plant_id", "lower"(TRIM(BOTH FROM "name")));

CREATE INDEX "idx_plants_archived" ON "public"."plants" USING "btree" ("household_id", "archived");

CREATE INDEX "idx_plants_household_id" ON "public"."plants" USING "btree" ("household_id");

CREATE INDEX "idx_plants_parent" ON "public"."plants" USING "btree" ("household_id", "parent_plant_id");

CREATE INDEX "idx_tags_color" ON "public"."tags" USING "btree" ("color");

CREATE INDEX "idx_tags_household_id" ON "public"."tags" USING "btree" ("household_id");

CREATE INDEX "idx_tags_name" ON "public"."tags" USING "btree" ("name");

CREATE UNIQUE INDEX "idx_tags_unique_per_household" ON "public"."tags" USING "btree" ("household_id", "lower"(TRIM(BOTH FROM "name")), "upper"("color"));

CREATE OR REPLACE TRIGGER "plants_guard_lineage_trigger" BEFORE INSERT OR UPDATE OF "parent_plant_id", "household_id" ON "public"."plants" FOR EACH ROW EXECUTE FUNCTION "public"."plants_guard_lineage"();

CREATE OR REPLACE TRIGGER "update_events_updated_at" BEFORE UPDATE ON "public"."events" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

CREATE OR REPLACE TRIGGER "update_households_updated_at" BEFORE UPDATE ON "public"."households" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

CREATE OR REPLACE TRIGGER "update_plant_notes_updated_at" BEFORE UPDATE ON "public"."plant_notes" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

CREATE OR REPLACE TRIGGER "update_plant_photos_updated_at" BEFORE UPDATE ON "public"."plant_photos" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

CREATE OR REPLACE TRIGGER "update_plant_tags_updated_at" BEFORE UPDATE ON "public"."plant_tags_old" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

CREATE OR REPLACE TRIGGER "update_plants_updated_at" BEFORE UPDATE ON "public"."plants" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

CREATE OR REPLACE TRIGGER "update_tags_updated_at" BEFORE UPDATE ON "public"."tags" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();

ALTER TABLE ONLY "public"."activity_log"
    ADD CONSTRAINT "activity_log_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."events"
    ADD CONSTRAINT "care_events_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id");

ALTER TABLE ONLY "public"."events"
    ADD CONSTRAINT "care_events_plant_id_fkey" FOREIGN KEY ("plant_id") REFERENCES "public"."plants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."events"
    ADD CONSTRAINT "events_child_plant_id_fkey" FOREIGN KEY ("child_plant_id") REFERENCES "public"."plants"("id") ON DELETE SET NULL;

ALTER TABLE ONLY "public"."events"
    ADD CONSTRAINT "events_parent_plant_id_fkey" FOREIGN KEY ("parent_plant_id") REFERENCES "public"."plants"("id") ON DELETE SET NULL;

ALTER TABLE ONLY "public"."household_member_devices"
    ADD CONSTRAINT "household_member_devices_auth_user_id_fkey" FOREIGN KEY ("auth_user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."household_member_devices"
    ADD CONSTRAINT "household_member_devices_member_id_fkey" FOREIGN KEY ("member_id") REFERENCES "public"."household_members"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."household_members"
    ADD CONSTRAINT "household_members_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."plant_notes"
    ADD CONSTRAINT "plant_notes_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id");

ALTER TABLE ONLY "public"."plant_notes"
    ADD CONSTRAINT "plant_notes_plant_id_fkey" FOREIGN KEY ("plant_id") REFERENCES "public"."plants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."plant_photos"
    ADD CONSTRAINT "plant_photos_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "public"."events"("id") ON DELETE SET NULL;

ALTER TABLE ONLY "public"."plant_photos"
    ADD CONSTRAINT "plant_photos_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id");

ALTER TABLE ONLY "public"."plant_photos"
    ADD CONSTRAINT "plant_photos_plant_id_fkey" FOREIGN KEY ("plant_id") REFERENCES "public"."plants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."plant_tags_old"
    ADD CONSTRAINT "plant_tags_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id");

ALTER TABLE ONLY "public"."plant_tags"
    ADD CONSTRAINT "plant_tags_junction_plant_id_fkey" FOREIGN KEY ("plant_id") REFERENCES "public"."plants"("id");

ALTER TABLE ONLY "public"."plant_tags"
    ADD CONSTRAINT "plant_tags_junction_tag_id_fkey" FOREIGN KEY ("tag_id") REFERENCES "public"."tags"("id");

ALTER TABLE ONLY "public"."plant_tags_old"
    ADD CONSTRAINT "plant_tags_plant_id_fkey" FOREIGN KEY ("plant_id") REFERENCES "public"."plants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."plants"
    ADD CONSTRAINT "plants_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id");

ALTER TABLE ONLY "public"."plants"
    ADD CONSTRAINT "plants_parent_plant_id_fkey" FOREIGN KEY ("parent_plant_id") REFERENCES "public"."plants"("id") ON DELETE SET NULL;

ALTER TABLE ONLY "public"."tags"
    ADD CONSTRAINT "tags_household_id_fkey" FOREIGN KEY ("household_id") REFERENCES "public"."households"("id");

CREATE POLICY "Admins delete their household" ON "public"."households" FOR DELETE TO "authenticated" USING ("private"."is_household_admin"("id"));

CREATE POLICY "Admins remove members, members leave" ON "public"."household_members" FOR DELETE TO "authenticated" USING (("private"."is_household_admin"("household_id") OR ("id" IN ( SELECT "private"."my_member_ids"() AS "my_member_ids"))));

CREATE POLICY "Admins update household members" ON "public"."household_members" FOR UPDATE TO "authenticated" USING ("private"."is_household_admin"("household_id")) WITH CHECK ("private"."is_household_admin"("household_id"));

CREATE POLICY "Admins update their household" ON "public"."households" FOR UPDATE TO "authenticated" USING ("private"."is_household_admin"("id")) WITH CHECK ("private"."is_household_admin"("id"));

CREATE POLICY "Allow all operations on plant_tags" ON "public"."plant_tags_old" USING (true) WITH CHECK (true);

CREATE POLICY "Devices read their own links" ON "public"."household_member_devices" FOR SELECT TO "authenticated" USING (("auth_user_id" = "auth"."uid"()));

CREATE POLICY "Members add household activity" ON "public"."activity_log" FOR INSERT TO "authenticated" WITH CHECK (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members manage household events" ON "public"."events" TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))) WITH CHECK (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members manage household notes" ON "public"."plant_notes" TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))) WITH CHECK (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members manage household photos" ON "public"."plant_photos" TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))) WITH CHECK (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members manage household plant tags" ON "public"."plant_tags" TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."plants" "p"
  WHERE (("p"."id" = "plant_tags"."plant_id") AND ("p"."household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."plants" "p"
     JOIN "public"."tags" "t" ON (("t"."household_id" = "p"."household_id")))
  WHERE (("p"."id" = "plant_tags"."plant_id") AND ("t"."id" = "plant_tags"."tag_id") AND ("p"."household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))))));

CREATE POLICY "Members manage household plants" ON "public"."plants" TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))) WITH CHECK (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members manage household tags" ON "public"."tags" TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))) WITH CHECK (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members read household activity" ON "public"."activity_log" FOR SELECT TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members read household members" ON "public"."household_members" FOR SELECT TO "authenticated" USING (("household_id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Members read their household" ON "public"."households" FOR SELECT TO "authenticated" USING (("id" IN ( SELECT "private"."my_household_ids"() AS "my_household_ids")));

CREATE POLICY "Users can delete household plant tags" ON "public"."plant_tags_old" FOR DELETE USING ((("auth"."role"() = 'authenticated'::"text") AND ("household_id" IN ( SELECT "household_members"."household_id"
   FROM "public"."household_members"
  WHERE (("household_members"."user_id" = "auth"."uid"()) OR ("household_members"."user_name" = "auth"."email"()))))));

CREATE POLICY "Users can insert household plant tags" ON "public"."plant_tags_old" FOR INSERT WITH CHECK ((("auth"."role"() = 'authenticated'::"text") AND ("household_id" IN ( SELECT "household_members"."household_id"
   FROM "public"."household_members"
  WHERE (("household_members"."user_id" = "auth"."uid"()) OR ("household_members"."user_name" = "auth"."email"()))))));

CREATE POLICY "Users can update household plant tags" ON "public"."plant_tags_old" FOR UPDATE USING ((("auth"."role"() = 'authenticated'::"text") AND ("household_id" IN ( SELECT "household_members"."household_id"
   FROM "public"."household_members"
  WHERE (("household_members"."user_id" = "auth"."uid"()) OR ("household_members"."user_name" = "auth"."email"()))))));

CREATE POLICY "Users can view household plant tags" ON "public"."plant_tags_old" FOR SELECT USING ((("auth"."role"() = 'authenticated'::"text") AND ("household_id" IN ( SELECT "household_members"."household_id"
   FROM "public"."household_members"
  WHERE (("household_members"."user_id" = "auth"."uid"()) OR ("household_members"."user_name" = "auth"."email"()))))));

ALTER TABLE "public"."activity_log" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."household_member_devices" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."household_members" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."households" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."plant_notes" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."plant_photos" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."plant_tags" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."plant_tags_old" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."plants" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."tags" ENABLE ROW LEVEL SECURITY;

ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";

ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."events";

ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."plant_photos";

ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."plant_tags";

ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."plants";

ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."tags";

-- Supabase's default privileges give anon and authenticated every right on
-- each new table and function in public. The live projects revoked those
-- (20261124000000_household_rls_lockdown), but pg_dump only records the grants
-- that remain, so clear them here and let the grants below add back exactly
-- what the live projects have.
REVOKE ALL ON ALL TABLES IN SCHEMA "public" FROM "anon", "authenticated";
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "public" FROM "anon", "authenticated";

GRANT USAGE ON SCHEMA "private" TO "authenticated";

GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";

REVOKE ALL ON FUNCTION "private"."is_household_admin"("p_household_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "private"."is_household_admin"("p_household_id" "text") TO "authenticated";

REVOKE ALL ON FUNCTION "private"."link_device"("p_member_id" "uuid") FROM PUBLIC;

REVOKE ALL ON FUNCTION "private"."my_household_ids"() FROM PUBLIC;
GRANT ALL ON FUNCTION "private"."my_household_ids"() TO "authenticated";

REVOKE ALL ON FUNCTION "private"."my_member_ids"() FROM PUBLIC;
GRANT ALL ON FUNCTION "private"."my_member_ids"() TO "authenticated";

REVOKE ALL ON FUNCTION "private"."new_household_code"() FROM PUBLIC;

REVOKE ALL ON FUNCTION "private"."photo_object_household"("p_name" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "private"."photo_object_household"("p_name" "text") TO "authenticated";

REVOKE ALL ON FUNCTION "public"."claim_household_membership"("p_household_id" "text", "p_user_name" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."claim_household_membership"("p_household_id" "text", "p_user_name" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."claim_household_membership"("p_household_id" "text", "p_user_name" "text") TO "service_role";

REVOKE ALL ON FUNCTION "public"."create_household"("household_name" "text", "admin_user_name" "text", "admin_user_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_household"("household_name" "text", "admin_user_name" "text", "admin_user_id" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_household"("household_name" "text", "admin_user_name" "text", "admin_user_id" "text") TO "service_role";

REVOKE ALL ON FUNCTION "public"."generate_household_code"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."generate_household_code"() TO "service_role";

GRANT ALL ON FUNCTION "public"."get_user_household_id"("target_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."get_user_household_id"("target_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_user_household_id"("target_user_id" "uuid") TO "service_role";

GRANT ALL ON FUNCTION "public"."is_household_admin"("target_household_id" "text", "target_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."is_household_admin"("target_household_id" "text", "target_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_household_admin"("target_household_id" "text", "target_user_id" "uuid") TO "service_role";

GRANT ALL ON FUNCTION "public"."is_household_member"("target_household_id" "text", "target_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."is_household_member"("target_household_id" "text", "target_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_household_member"("target_household_id" "text", "target_user_id" "uuid") TO "service_role";

REVOKE ALL ON FUNCTION "public"."join_household"("household_code" "text", "member_user_name" "text", "member_user_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."join_household"("household_code" "text", "member_user_name" "text", "member_user_id" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."join_household"("household_code" "text", "member_user_name" "text", "member_user_id" "text") TO "service_role";

GRANT ALL ON FUNCTION "public"."migrate_existing_data_to_household"("target_household_id" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."migrate_existing_data_to_household"("target_household_id" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."migrate_existing_data_to_household"("target_household_id" "text") TO "service_role";

GRANT ALL ON FUNCTION "public"."plants_guard_lineage"() TO "anon";
GRANT ALL ON FUNCTION "public"."plants_guard_lineage"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."plants_guard_lineage"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."regenerate_household_code"("p_household_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."regenerate_household_code"("p_household_id" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."regenerate_household_code"("p_household_id" "text") TO "service_role";

GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."validate_household_code"("p_code" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."validate_household_code"("p_code" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."validate_household_code"("p_code" "text") TO "service_role";

GRANT ALL ON TABLE "public"."activity_log" TO "authenticated";
GRANT ALL ON TABLE "public"."activity_log" TO "service_role";

GRANT ALL ON TABLE "public"."events" TO "authenticated";
GRANT ALL ON TABLE "public"."events" TO "service_role";

GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."household_member_devices" TO "authenticated";
GRANT ALL ON TABLE "public"."household_member_devices" TO "service_role";

GRANT ALL ON TABLE "public"."household_members" TO "authenticated";
GRANT ALL ON TABLE "public"."household_members" TO "service_role";

GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."households" TO "authenticated";
GRANT ALL ON TABLE "public"."households" TO "service_role";

GRANT UPDATE("name") ON TABLE "public"."households" TO "authenticated";

GRANT ALL ON TABLE "public"."plant_notes" TO "authenticated";
GRANT ALL ON TABLE "public"."plant_notes" TO "service_role";

GRANT ALL ON TABLE "public"."plant_photos" TO "authenticated";
GRANT ALL ON TABLE "public"."plant_photos" TO "service_role";

GRANT ALL ON TABLE "public"."plant_tags" TO "authenticated";
GRANT ALL ON TABLE "public"."plant_tags" TO "service_role";

GRANT ALL ON TABLE "public"."plant_tags_old" TO "anon";
GRANT ALL ON TABLE "public"."plant_tags_old" TO "authenticated";
GRANT ALL ON TABLE "public"."plant_tags_old" TO "service_role";

GRANT ALL ON TABLE "public"."plants" TO "authenticated";
GRANT ALL ON TABLE "public"."plants" TO "service_role";

GRANT ALL ON TABLE "public"."tags" TO "authenticated";
GRANT ALL ON TABLE "public"."tags" TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";



-- Storage: the plant-photos bucket (private) and its policies on
-- storage.objects. Photo files are named "<plant id>_...", and
-- private.photo_object_household() maps a file name to its plant's household.
-- The live projects created the bucket in the dashboard; ON CONFLICT keeps
-- this safe where it already exists.

INSERT INTO "storage"."buckets" ("id", "name", "public")
VALUES ('plant-photos', 'plant-photos', false)
ON CONFLICT ("id") DO UPDATE SET "public" = false;

CREATE POLICY "Members delete household photos" ON "storage"."objects" FOR DELETE TO "authenticated" USING ((("bucket_id" = 'plant-photos'::"text") AND ("private"."photo_object_household"("name") IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))));

CREATE POLICY "Members read household photos" ON "storage"."objects" FOR SELECT TO "authenticated" USING ((("bucket_id" = 'plant-photos'::"text") AND ("private"."photo_object_household"("name") IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))));

CREATE POLICY "Members upload household photos" ON "storage"."objects" FOR INSERT TO "authenticated" WITH CHECK ((("bucket_id" = 'plant-photos'::"text") AND ("private"."photo_object_household"("name") IN ( SELECT "private"."my_household_ids"() AS "my_household_ids"))));

RESET ALL;
