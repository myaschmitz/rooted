# Technical documentation

## Architecture overview

Rooted is a React Native application built with Expo SDK 54 and Expo Router. It targets iOS, Android, and web from one TypeScript codebase. Supabase provides PostgreSQL data, photo storage, and realtime change notifications.

The application uses a service-oriented architecture:

```text
Screens and components
        |
Query and UI hooks
        |
Static service classes
        |
Supabase PostgreSQL / Storage / Realtime
```

Components do not query Supabase directly. Query hooks in `hooks/queries.ts` call service methods and coordinate TanStack React Query. Services enforce household scope, caching, storage, and error mapping.

## Core technologies

- **Expo SDK 54 and React Native 0.81** - cross-platform application runtime
- **Expo Router 6** - file-based navigation
- **Supabase** - PostgreSQL, Storage, RPC functions, and Realtime
- **TanStack React Query 5** - server-state queries and mutations
- **MMKV** - persistent native response cache
- **localStorage** - persistent web response cache
- **AsyncStorage** - household session and user preferences
- **expo-image** - image rendering and disk/memory caching
- **expo-image-manipulator** - photo resizing and compression
- **Sentry** - error and crash monitoring
- **TypeScript** - strict application types and generated database types

## Project structure

```text
app/                    Expo Router screens and layouts
components/             Reusable and feature components
constants/              Domain configuration and query keys
contexts/               Theme, alerts, and web modal state
errors/                 Domain error mapping
hooks/                  Query and UI hooks
services/               Business logic and platform services
styles/                 Theme tokens
supabase/migrations/    Database migrations
types/                  Domain and generated database types
utils/                  Shared utilities and initialization
__tests__/              Service, component, and integration tests
```

## Service and query flow

Services are static classes such as `PlantService`, `EventService`, `PhotoService`, `TagService`, and `HouseholdService`. Database-facing methods generally follow this sequence:

1. Load the current household session.
2. Build a household-specific key with `CacheKeyBuilder`.
3. Return a valid cached value when available.
4. Query Supabase with `household_id` and entity filters.
5. Store the response using the appropriate `CACHE_TTL`.
6. Map database failures to domain errors.

Example:

```typescript
const session = await HouseholdService.getUserSession();
if (!session?.household_id) {
  throw new Error("No household session found");
}

const cacheKey = CacheKeyBuilder.plant(plantId, session.household_id);
const cached = await CacheService.getCachedResponse<Plant>(cacheKey);
if (cached) {
  return cached;
}

const { data, error } = await supabase
  .from(DB_TABLES.PLANTS)
  .select("*")
  .eq(DB_COLUMNS.HOUSEHOLD_ID, session.household_id)
  .eq("id", plantId)
  .single();
```

React Query keys are centralized in `constants/queryKeys.ts`. Mutations invalidate React Query and persistent cache state through `CacheInvalidationService.invalidateOnUserAction(...)`.

## Platform-specific services

Platform differences use Metro module suffixes and are imported without the suffix:

```text
PhotoService.native.ts
PhotoService.web.ts
CacheService.native.ts
CacheService.web.ts
CachedPhotoService.native.ts
CachedPhotoService.web.ts
```

Native builds use filesystem-backed image caching and MMKV. Web uses browser APIs and localStorage.

## Data and household isolation

Supabase PostgreSQL is the source of truth. Core tables include:

- `plants`
- `events`
- `plant_photos`
- `plant_notes`
- `tags`
- `plant_tags`
- `households`
- `household_members`
- `household_member_devices`
- `activity_log`

Database row-level security enforces household isolation: every policy only matches rows whose `household_id` belongs to a household the signed-in device is linked to (see below). Services also filter by the current `household_id`, which keeps queries narrow but is not what protects the data.

The whole schema is defined in `supabase/migrations/`: `20261130000000_baseline.sql` creates every table, function, trigger, policy, grant, the realtime publication's tables and the private `plant-photos` bucket with its storage policies, and later migrations change it from there. The baseline is a dump of the live dev project as it was. The migrations after it cleaned up what it carried over:

- `20261130000001_align_plant_tags_with_prod.sql` gave dev prod's cascading `plant_tags` foreign keys and removed an extra policy dev had on the legacy `plant_tags_old` table.
- `20261130000002_drop_legacy_schema.sql` dropped `plant_tags_old` (tags from before the many-to-many restructure) and the household functions from before row-level security. The policies use the `private.*` helpers.
- `20261130000003_cascade_household_deletes.sql` made every table that references `households` cascade, so deleting a household deletes all of its data.

The `events` table's constraints and indexes still have `care_events_*` names from before it was renamed.

Deleting a plant (`PlantService.deletePlant()`) goes through the `public.delete_plant(plant id, household id)` function (`20261206000000_delete_plant_function.sql`), which does all of the database work in one transaction: it checks the device belongs to the household, moves the plant's propagated children up to its own parent, deletes the plant (its events, photo rows, notes and tag links cascade; other events that point at it as parent or child lose that link) and writes the activity entry. It runs as the caller (`SECURITY INVOKER`), so row-level security still applies to every statement. The plant's photo files are removed from storage before the function is called (see Photos below).

Deleting a household (admins only, `HouseholdService.deleteHousehold()`) removes its photo files from storage first. The database cascade doesn't reach storage, and once the plants are gone the storage policies no longer let anyone delete their files.

Table and frequently used column names are centralized in `constants/domain.ts`. Schema changes belong in new files in `supabase/migrations/`, and generated database types live in `types/Database.ts`.

## Household session and authentication

Each app install signs in to Supabase anonymously (`HouseholdService.ensureSignedIn()`, which calls `supabase.auth.signInAnonymously()` once; supabase-js persists and refreshes the session). Anonymous sign-ins must be enabled for each Supabase project.

The database links that auth user to a `household_members` row through `household_member_devices`. A device is linked by:

- `create_household(household_name, admin_user_name)` - creates the household and an admin member
- `join_household(household_code, member_user_name)` - signs in as the member with that name (case-insensitive) or adds a new member
- `claim_household_membership(p_household_id, p_user_name)` - run on every launch by `HouseholdService.restoreSession()`; links the member already stored on the device and refreshes its role, but never creates one

Households have an `id`, which every table's `household_id` refers to and which never changes, and a separate `join_code`, which people share and type to join. Both start out as the same `H` + 7 character value; "Generate new invite code" (`regenerate_household_code`) replaces only `join_code`, so the old code stops working and no data moves. The app stores the `id` in its session; `join_household` returns it.

A device belongs to one household at a time. These functions, `validate_household_code` and `regenerate_household_code` are `SECURITY DEFINER`; the policy helpers live in the unexposed `private` schema. The anon role has no table access.

What members can do is enforced in the database: any member reads and writes household data, the activity log is append-only, only admins rename or delete the household and change or remove members, and anyone can leave. Policies and functions are in `supabase/migrations/20261130000000_baseline.sql`.

`HouseholdService` also keeps the household session in AsyncStorage:

```typescript
interface UserSession {
  user_name: string;
  household_id: string;
  role: "admin" | "member";
}
```

Identity is still "household code plus name": anyone with the code can join, or sign in as an existing member by typing their name. Accounts with signup, login and recovery are future work.

## Server state and caching

### React Query

Query hooks in `hooks/queries.ts` cover plants, events, photos, tags, statistics, and archived plants. Defaults are centralized in `QUERY_CLIENT_CONFIG`:

- Five-minute default stale time
- Thirty-minute default garbage-collection time
- Exponential retry with a thirty-second maximum delay
- Refetch on reconnect

### Persistent response cache

`CacheService` supplements React Query:

- **Native:** MMKV plus an in-memory map
- **Web:** localStorage plus an in-memory map
- TTL-based expiration
- Pattern invalidation and expired-entry cleanup
- Bounded memory cache

Persistent response caching improves startup and reconnect behavior, but it is not a complete offline-write system. Mutations still require connectivity and there is no mutation queue or conflict resolution.

### Realtime updates

`useRealtimeUpdates` manages one shared Supabase Realtime channel for plants, events, and plant photos. Incoming changes invalidate related React Query keys. The subscription retries channel errors with bounded exponential backoff.

## Photo pipeline

Supabase Storage is the durable photo store. Native and web services share the same database and storage model.

### Upload

1. The user captures or selects a photo.
2. `PhotoProcessingService` creates:
   - an optimized JPEG with a maximum 2048-pixel edge at 0.8 quality;
   - a 300-pixel thumbnail at 0.7 quality.
3. `PhotoService` uploads both files to the `plant-photos` Supabase Storage bucket.
4. A `plant_photos` row stores the files' public-style storage URLs, caption, timestamp, household, plant, and optional event.
5. If database persistence fails, `PhotoStorageService` removes uploaded files.
6. Native temporary processing files are deleted.

### Access

The `plant-photos` bucket is private. File names start with the plant's id (`<plant id>_<timestamp>.jpg`, `<plant id>_event_<event id>_<timestamp>.jpg`, plus `_thumb` variants), and the storage rules use that to find the owning household: a signed-in device can read, upload or delete a file only if the plant belongs to its household. The anon key gets nothing. Rules are in `supabase/migrations/20261130000000_baseline.sql`.

The stored URLs don't load on their own. Every `PhotoService` method that returns photos passes them through `PhotoUrlService`, which replaces `file_path` and `thumbnail_path` with signed links (24 hours, one batched request). Links are saved on the device and reused until two hours before they expire, so `expo-image` and the native photo cache, which key on URL, keep their cache hits across refreshes and launches. Code that reads `plant_photos` rows directly (data export, thumbnail generation) signs with `PhotoUrlService.signUrl` before downloading.

Because the rules look up the plant, a plant's files have to be removed while the plant still exists: `PlantService.deletePlant` deletes them before calling `delete_plant`. Storage can't take part in the database transaction, so if the function then fails, the plant stays (without its photo files) and deleting it again finishes the job. The other order would leave files nobody can delete once the plant is gone.

### Reads and local caching

- List views request thumbnails.
- Full-size images are loaded only for viewers and downloads.
- The photo viewer shows the thumbnail immediately and swaps in the full-size image once it has downloaded. It downloads the viewed photo first, then the next and previous ones (`PhotoPrefetchService` on native, `expo-image` prefetch on web).
- `expo-image` provides memory/disk caching.
- Native `CachedPhotoService` can retain downloaded photos and thumbnails in bounded filesystem caches.
- Web relies on browser and `expo-image` caching.

### Deletion

Photo deletion removes database records and their corresponding Supabase Storage objects. Storage deletion is batched and retried. Batch deletion deduplicates object names before removal.

## Navigation and responsive UI

The main tab layout contains:

- **Plants** - collection, search, filtering, batch care, and plant details
- **Calendar** - monthly care history with event details
- **Settings** - household, appearance, archive, date/time, data management, and about

Desktop web uses a sidebar and modal detail panels. Narrow web and native platforms use tab and stack navigation. Responsive decisions are centralized through `useBreakpoint()`.

Important routes include:

```text
app/(tabs)/index.tsx
app/(tabs)/calendar.tsx
app/(tabs)/settings.tsx
app/plant/[id].tsx
app/event/[id].tsx
app/add-plant.tsx
app/edit-plant.tsx
app/log-care.tsx
app/edit-care-event.tsx
app/archived-plants.tsx
app/welcome.tsx
```

## Care events

Supported event types include watering, fertilizing, fertigating, pruning, pest spotting, insecticide treatment, repotting, and other custom care. Events support notes, backdating, optional event photos, and type-specific metadata.

`EventService` also provides aggregate statistics and last-event queries. Statistics exist at the service/query layer but are not yet presented as a complete insights feature.

## Preferences and theming

Theme, date format, time format, sorting, filtering, and pinned selections are stored in AsyncStorage. `ThemeContext` exposes semantic theme colors and supports light, dark, and system modes. `DateTimeService` and dayjs provide shared date formatting.

## Monitoring

Sentry initialization is environment-aware. Development diagnostics use the shared logger, while unexpected failures may be reported through `console.error` and Sentry.

## Testing

Jest, ts-jest, and React Native Testing Library cover service and integration behavior. Tests mirror source areas under `__tests__/`.

```bash
npm test
npm run test:watch
npm run test:coverage
```

The current Jest `testMatch` includes service and integration suites. Component tests exist but still need to be added to the default match and expanded across screens and hooks.

## Development and deployment

```bash
npm start          # Standard Expo development server
npm run start:dev  # Development client and development environment
npm run ios
npm run android
npm run web
```

EAS profiles in `eas.json` define development, preview, and production builds. `app.config.js` configures separate development bundle identifiers and schemes.

Supabase environments are managed with:

```bash
npm run db:link:dev
npm run db:link:prod
npm run db:push
```

`cat supabase/.temp/project-ref` shows which project is linked. Use the Homebrew `supabase` CLI (v2) that the npm scripts call; `npx supabase` pulls v3, which rejects this `config.toml`.

### Database schema and migrations

`supabase/migrations/` rebuilds the whole database. To get a local copy (needs Docker):

```bash
supabase start      # full local stack; `supabase db start` starts only Postgres
supabase db reset   # drop the local database and apply every migration again
```

For a schema change, add a new migration with `supabase migration new <name>`, try it with `supabase db reset`, then `npm run db:push` to dev and, once verified, to prod. Its version must be later than `20261130000003`; a file created before December 1, 2026 gets an earlier timestamp and needs renaming.

`20261130000000_baseline.sql` replaced the 16 earlier migrations (they are in git history before the baseline commit). It reuses the last one's version, so projects that already ran all 16 treat it as applied. Each live project had to drop the other 15 versions from its migration history once, after the baseline was merged:

```bash
supabase migration repair --status reverted 20240901000000 20240902000000 20240903000000 20240904000000 20241001000000 20241002000000 20241003000000 20241104000000 20260524000000 20260525000000 20260824000000 20260825000000 20261124000000 20261127000000 20261128000000
```

`migration repair` only edits the history table (`supabase_migrations.schema_migrations`); it runs no schema SQL. Afterwards `supabase migration list` shows `20261130000000` on both sides, and `npm run db:push` applies only the migrations after it (starting with `20261130000001`). Until a project is repaired, `db push` to it stops with "Remote migration versions not found in local migrations directory", which is safe.

Public runtime configuration includes the Supabase URL, anonymous key, environment name, and optional Sentry DSN. Secrets must not be embedded in `EXPO_PUBLIC_` variables.

## Known limitations

- No offline mutation queue or conflict resolution
- No complete user account authentication flow
- No backup/restore, export, reminders, or notifications
- Platform release readiness requires continued device and browser QA

See [TASKS.md](TASKS.md) for the maintained backlog.
