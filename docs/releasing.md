# Releasing

A tag `<name>-v<major>.<minor>.<revision>` releases that plug-in alone:

1. Set the new `VERSION` in `plugins/<name>/<name>.lrdevplugin/Info.lua` and turn the changelog's
   `[Unreleased]` items into a `## [<version>] - <date>` section of `CHANGELOG.md`. Before dating it, check the
   section lists every user-visible change since the last tag
   (`git log --no-merges <name>-v<last>..origin/main -- plugins/<name> tools/lua`) and sort it, most significant
   first: new features; what an updater must do or will notice at once; fixes; everything else. Commit and push to
   `main`, and wait for CI to pass.
2. Tag that commit on `main` and push the tag: `git tag <name>-v0.1.0 origin/main && git push origin <name>-v0.1.0`.
3. The release workflow (`.github/workflows/release.yml`) checks the tag is on `main`, runs the same checks as CI,
   and runs `lrp.py release <tag>`, which checks that the plug-in exists and that its `VERSION` and changelog section
   match the tag. It publishes a release titled "<display name> <version>" holding `<name>-<version>.zip`
   (the plug-in as `<name>.lrplugin/`, with its `LICENSE` and `README.md`), its `.sha256`, and the changelog section as notes (wrapped lines inside a list item are joined into one). Other plug-ins aren't
   touched.

`python3 tools/lrp.py release <tag>` builds the same files into `dist/` locally, without publishing.

Zips are reproducible on any machine: entries sorted and stored (not compressed), fixed times and modes, no dotfiles. **Verify a release** (Actions ▸ Verify a
release ▸ Run workflow, with a tag) rebuilds the tag and compares it with the published zip byte for byte.

GitHub's "latest release" is per repository, so it points at whichever plug-in shipped last. Each plug-in's README
links to its own releases instead
(`https://github.com/clydecbrown/lightroom-plugins/releases?q=<name>-v&expanded=true`).
