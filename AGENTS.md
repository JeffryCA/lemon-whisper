# LemonWhisper

## Build and release cleanup

- Keep generated build files in a temporary directory when practical. Remove abandoned probes, test bundles, and staging files as soon as they are no longer needed.
- After a local app update or release, verify the running app or published download before deleting the build used to produce it. Once verified, remove superseded app copies and rollback bundles, generated archives and disk images, temporary downloads, and stale local build products from this project.
- Use commits and release tags for rollback. Rebuild the needed version from source.
- Preserve installed apps, published release downloads, source files, user settings, transcription history, and model data. Leave build outputs still in use by an active task.
