# Changelog

## [Unreleased]

- Probe window: observers, polls and a timestamped event log.
- Sync of selection, module, view (from Chromaforge) and source (all photographs, folder, collection) in both directions.
- Echo and ordering logic (`Sync`), with tests; a side that can't apply part of a snapshot keeps the difference instead of
  reporting it back.
- Bridge helper for Chromaforge (sockets or spool files), with a fake LrC for testing it.
