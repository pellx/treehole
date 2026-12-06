# Treehole Flutter SDK snapshot

Source: `sdk/flutter` in `pellx/treehole_backend_nestjs`, based on commit `52b87a9332ec07437b13c806ccc07cb66e557e28` plus the current authentication response model changes (`saved_account` card fields and optional test-only SMS `scene`, and explicit session binding for phone changes and device management).

The snapshot is bundled so a standalone App checkout can resolve dependencies in release CI. To update it, copy the upstream `lib/`, `pubspec.yaml` and `README.md`, record the source revision here, and run the App tests against this copy.
