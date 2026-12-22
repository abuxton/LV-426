# Proposal

## Why

The family server is back up on Minecraft 1.16.5, a release from January 2021. Today's launcher defaults to the newest release (26.4.1, December 2026), so every player has to pick an old version by hand to join. The server also misses six years of game updates and fixes.

Upgrading a world is one-way: once a newer version opens it, 1.16.5 can't open it again. The world holds years of the family's builds. So the upgrade has to be slow, with checks at every step, and a way back that has been tested.

## What Changes

- **Safety copy:** before any conversion, take a full copy of the 1.16.5 server to `_pre-upgrade/` in the backup bucket and check it matches the live files.
- **Rehearsal:** run the whole upgrade on a copy of the server directory. The live 1.16.5 directory stays untouched until the owner has walked around the upgraded copy and approved it.
- **Upgrade in steps:** go through stable milestone releases (1.16.5 → 1.17.1 → 1.18.2 → 1.20.4 → 1.21.11 → 26.4.1). Each step converts every chunk up front and checks the log for errors before the next one starts.
- **Verified downloads:** download each server jar from Mojang and check it against the SHA-1 published in Mojang's version manifest. A jar that doesn't match is refused.
- **Java follows the game version:** the server picks the Java runtime from the game version instead of always using Java 11. 1.17.1 to 1.20.4 run on Java 17, 1.21.11 on Java 21 and 26.x on Java 25.
- **Terraform matches the live server:** `mc_version` becomes 26.4.1, Java and heap size follow it, and a rebuild from the backup gives the same upgraded server.
- **Rollback:** going back to 1.16.5 is written down and tested on the rehearsal copy.
- **Player continuity:** the whitelist, ops list, ban lists, player inventories and positions carry over.
- **BREAKING:** after cutover, players must use the latest Java Edition release. A 1.16.5 client can't connect.

## Capabilities

### New Capabilities
- `minecraft-upgrade`: how the server moves to a newer Minecraft version. This covers the safety copy, rehearsal, step-by-step conversion, jar checks, owner approval and rollback.

### Modified Capabilities
- `minecraft-server`: the "Run the pinned game version" requirement changes. The pinned version moves from 1.16.5 to 26.4.1, and the Java runtime follows the version. The restore also skips every `_pre-*` safety copy, not only `_pre-rebuild/`. This capability is introduced by `modernise-lv426-terraform`, so that change must be archived before this one.

## Impact

- **Code:**
  - `terraform/minecraft/variables.tf`: the `mc_version` default and a Java version lookup.
  - `terraform/minecraft/templates/user-data.sh.tftpl`: the Java package, the restore exclude and the heap.
  - `terraform/minecraft/main.tf`: template inputs.
- **Live system:** one maintenance window with the server stopped while the rehearsal runs and the owner checks it. Then a short cutover.
- **Instance:** Corretto 17, 21 and 25 are installed alongside 11. Disk use goes up by about 1 GB for each rehearsal copy, with 17 GB free.
- **S3:** one new `_pre-upgrade/` prefix of about 1.2 GB, kept until the owner signs off on the upgrade.
- **Players:** each family member updates their launcher installation to the latest release.
- **Docs:** `docs/minecraft.md`, which covers the upgrade procedure, how to roll back, and that clients must use the latest version.
