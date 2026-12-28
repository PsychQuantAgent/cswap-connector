## 1. Wrapper

- [x] 1.1 One folder per version, following "One folder per version, and the path says which version it is" and "`bin/` belongs to 0.6.0 and older"; it covers "Each version has its own program". Verify: `WrapperVersionTests` runs the wrapper of 0.6.0, unchanged, in turns with this one, and two versions that install at once; `WrapperInstallTests` passes.
- [x] 1.2 [after: 1.1] The note of the last use, following "Unused for 14 days"; it covers "The usual case is not slower". Verify: `WrapperVersionTests` passes, and the wrapper is measured before and after.

## 2. Registrations

- [x] 2.1 [after: 1.1] Following "A registration names the program of its version"; it covers "A registration keeps its version". Verify: `RegisteredVersionTests` and `WrapperVersionTests` pass, and a trial with launchd under its own label kills the watcher after an update.

## 3. Clean-up

- [x] 3.1 [after: 1.2] `ProgramVersions`, following "Registered and running versions stay, whatever their age" and "In doubt a version stays"; it covers "Unused versions are removed" and "Only version folders are removed". Verify: `ProgramVersionsTests` passes.
- [x] 3.2 [after: 3.1] The call, following "The clean-up runs in `usage-update`". Verify: `ProgramVersionsTests` runs the built program with an open session of an old version.

## 4. Texts

- [x] 4.1 [after: 3.2] README, CHANGELOG and plugin CLAUDE.md. Verify: content review against the specs.
