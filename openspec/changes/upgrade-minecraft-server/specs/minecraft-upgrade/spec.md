# Spec Delta

## Purpose

Moves the family Minecraft server to a newer game version without risking the
world: a verified safety copy first, a rehearsal the owner approves, and a
tested way back.

## ADDED Requirements

### Requirement: Safety copy before conversion
Before any server jar newer than the running version opens the world, a full
copy of the server directory SHALL exist under `_pre-upgrade/` in the backup
bucket, taken with the server stopped and matching the live files.

#### Scenario: Copy taken and checked
- **WHEN** an upgrade starts
- **THEN** the server is stopped and its directory is copied to `_pre-upgrade/`
- **AND** the copy's object count and total size match the live directory before any conversion begins

#### Scenario: Copy does not match
- **WHEN** the copy's object count or total size differs from the live directory
- **THEN** the upgrade stops and no newer jar is run

### Requirement: Rehearse on a copy
The upgrade SHALL run on a copy of the server directory. The live directory
SHALL stay unmodified until the owner approves the upgraded copy.

#### Scenario: Live directory untouched during rehearsal
- **WHEN** the rehearsal has converted the copy to the target version
- **THEN** every file in the live directory is byte-identical to the safety copy

#### Scenario: Owner inspects the rehearsal
- **WHEN** the rehearsal copy is running the target version
- **THEN** the owner can join it from their own computer without it being reachable from the internet

### Requirement: Step through milestone versions
The world SHALL be converted through a fixed sequence of release versions.
Each step SHALL convert every chunk before the next step starts.

#### Scenario: A step completes cleanly
- **WHEN** a step's server finishes converting the world and stops
- **THEN** its log shows the conversion finished and contains no ERROR lines about chunks, level data or player data
- **AND** only then does the next step start

#### Scenario: A step reports errors
- **WHEN** a step's log shows chunk, level or player data errors
- **THEN** the sequence stops at that step and the owner is told which step failed and why

### Requirement: Only verified server jars run
Every server jar SHALL come from Mojang's download service. Its SHA-1 SHALL
match the value in Mojang's version manifest for that version before it runs.

#### Scenario: Checksum mismatch
- **WHEN** a downloaded jar's SHA-1 does not match the manifest
- **THEN** the jar is deleted and the upgrade stops

### Requirement: Owner approves before cutover
The upgraded world SHALL replace the live world only after the owner confirms
they have joined the rehearsal and found their builds, inventory and
whitelist intact.

#### Scenario: Owner approves
- **WHEN** the owner approves the rehearsal
- **THEN** the upgraded directory becomes the live server directory and the server starts on the target version

#### Scenario: Owner rejects
- **WHEN** the owner rejects the rehearsal
- **THEN** the live 1.16.5 server starts again from its untouched directory, and no player-facing change remains

### Requirement: Tested rollback
Returning to the previous version SHALL be possible from `_pre-upgrade/` and
SHALL be shown to work before cutover.

#### Scenario: Rollback rehearsed
- **WHEN** the rollback procedure runs against a scratch directory restored from `_pre-upgrade/`
- **THEN** the previous version's server starts on it and loads the world without conversion

#### Scenario: Rollback after cutover
- **WHEN** the owner asks to roll back after cutover
- **THEN** the server returns to the previous version and the world as it was in `_pre-upgrade/`
- **AND** play since the cutover is lost, which the owner is told before the rollback runs

### Requirement: Players and permissions carry over
The whitelist, ops list, ban lists and every player's saved data SHALL survive
the upgrade.

#### Scenario: Whitelisted player after upgrade
- **WHEN** a player on the whitelist before the upgrade joins after it with a current client
- **THEN** they are admitted with their inventory and position from before the upgrade

#### Scenario: Old client
- **WHEN** a player connects with a 1.16.5 client after cutover
- **THEN** the server refuses the connection with an outdated-client message
