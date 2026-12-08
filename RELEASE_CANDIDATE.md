# Performance release candidate — 2026-12-08

Original WoW3.3.5a/build12340/Interface30300/Lua5.1 only. Local offline checks and manual controls cover the audited paths; raid alerts, disconnect prevention and combat reconnect acceptance remain open. No upstream PR is proposed by this branch.

Check the existing marks feature/mode/permission guards before decoding/decompressing/deserializing ignored messages. Active valid marks retain their wire and output; add five portable Lua5.1 regressions to lint CI. Ignored disabled malformed messages no longer produce codec diagnostics.
