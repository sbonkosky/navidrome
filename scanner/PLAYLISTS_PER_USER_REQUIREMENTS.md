# Per-User Auto Playlist Import Requirements

## Problem Statement

Current Navidrome auto playlist import is global and scanner-driven. Imported filesystem playlists are effectively synced as admin-owned playlists, not per-user playlists.

Desired behavior:

- Auto-import/sync playlists per user.
- Playlist file discovery should use `PlaylistsPath` relative to each library root.
- A user should only get auto-synced playlists from libraries assigned to that user.

Primary deployment pattern for this feature:

- `ND_MUSICFOLDER=/mnt/data/media/metube/audio`
- Per-user libraries:
  - `/mnt/data/media/metube/audio/user1`
  - `/mnt/data/media/metube/audio/user2`
- Playlist folder inside each user library:
  - `/mnt/data/media/metube/audio/user1/playlists/*.m3u8`
- Playlist entries are relative and stay inside that library, e.g.:
  - `../NIGHT WALK.mp3`

## Goals

1. Make auto playlist import/sync user-specific by library access.
2. Keep `PlaylistsPath` behavior and glob semantics, but apply it per library root.
3. Keep changes non-invasive and fork-maintainable.
4. Preserve existing behavior when feature is disabled.
5. Avoid DB migrations for this feature.
6. Keep admin access semantics unchanged (admins retain broad visibility/access).

## Non-Goals

1. Rework all playlist APIs/UI behavior outside scanner auto-import.
2. Change manual playlist creation/import behavior.
3. Introduce new playlist storage format (DB remains source of truth).
4. Implement cross-library playlist resolution policy changes for this feature.

## Compatibility and Invasiveness Constraints

1. Feature must be opt-in via config flag.
2. Default mode must remain exactly current behavior.
3. No schema changes or data migration.
4. Keep changes isolated to scanner/import path as much as possible.

## Functional Requirements

### FR1 - Feature Flag

Add a new config flag (name TBD, example: `Playlists.PerUserSync` / env `ND_PLAYLISTS_PER_USER_SYNC`):

- `false` (default): current behavior unchanged.
- `true`: enable per-user auto playlist sync behavior below.

### FR2 - User/Library Eligibility

When enabled, during scanner playlist phase:

1. For each folder eligible for playlist processing, determine its `LibraryID`.
2. Import that folder’s playlists for each user that has access to that library.
3. Users without access to the library must not get imports from that folder.
4. Admin users are not special-cased out; they are included according to their effective library access (typically all libraries).

### FR3 - Owner Assignment

For per-user mode, imported/synced playlists must be owned by the target user (not scanner admin context).

### FR4 - Sync Identity

Per-user sync must treat identity as `(owner_id, playlist_path)` in per-user mode.

Reason:

- Same file path may exist in multiple user libraries, or be imported for multiple users.
- Path-only matching is insufficient for per-user sync correctness.

### FR5 - `PlaylistsPath` Semantics

`PlaylistsPath` remains a relative glob filter evaluated against folder path relative to each library root.

Example:

- `PlaylistsPath = "playlists/**"` should match `user1/playlists` within `user1` library root and similarly for `user2`.

### FR6 - Existing Sync Behavior Preservation

For a matched per-user synced playlist:

1. Re-import should update tracks from file.
2. Existing editable metadata behavior should remain consistent with current sync semantics.
3. If sync is disabled on that playlist (`sync=false`), future file updates for that user/playlist should be skipped.

### FR7 - Manual Playlists Unchanged

Manual playlists (UI/API created, non-file-synced) are unaffected.

## Technical Notes (Implementation-Oriented)

1. Scanner currently executes with admin user context (`WithAdminUser`), so per-user import must explicitly set per-target user context for each import call.
2. Phase-4 playlist import (`scanner/phase_4_playlists.go`) is the main orchestration point for this feature.
3. Core import/update (`core/playlists.go`) currently matches synced playlists by path only; add mode-aware owner+path lookup for per-user mode.
4. Repository support likely needs a new lookup path:
   - `FindByPathAndOwner(path, ownerID)` (or equivalent query helper).
5. Keep old path-only lookup path when feature flag is disabled to minimize behavior drift.
6. Avoid changing DB schema; rely on existing `owner_id` and `path` columns.

## Assumptions for Initial Implementation

1. Playlist entries reference files within the same library (user-local paths).
2. User-to-library mapping is authoritative for import eligibility.
3. Admin users may have access to many/all libraries and should continue to see playlists according to that access.

## Open Decisions (Must Be Resolved Before Final Implementation)

1. Feature flag naming and config nesting style.
2. Logging verbosity for per-user import loops.

## Testing Requirements

### Unit/Integration Coverage

1. Flag off: behavior parity with current implementation.
2. Flag on:
   - Playlist imported for users with matching library access.
   - Playlist not imported for users without access.
   - Owner is correct for each imported playlist.
   - Same `path` can sync independently for different owners.
   - `sync=false` playlist is not updated by auto-import for that owner.
3. Existing scanner and playlist tests must continue to pass.

### Scenario Test (Target Layout)

Given:

- Library A path: `/.../audio/user1`, assigned only to `user1`
- Library B path: `/.../audio/user2`, assigned only to `user2`
- `PlaylistsPath=playlists/**`
- `user1/playlists/test.m3u8` with `../NIGHT WALK.mp3`

Expect:

1. `test.m3u8` imports/syncs only for `user1`.
2. `user2` does not get `test.m3u8`.
3. Updates to `test.m3u8` update only `user1`’s synced playlist.

## Rollout Plan

1. Add flag + implementation behind flag.
2. Add tests for flag-on behavior and regression tests for flag-off behavior.
3. Deploy with flag disabled first.
4. Enable flag in staging/prod and validate playlist ownership/results.

## Rebase/Fork Maintenance Guidance

1. Keep all new logic gated by one feature flag branch in scanner/core path.
2. Prefer additive helper methods over broad refactors.
3. Limit touched files to scanner phase, playlist core service, and playlist repository helper/query.
4. Avoid migrations to reduce upstream rebase conflict risk.
