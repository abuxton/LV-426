# Spec Delta

## MODIFIED Requirements

### Requirement: Restore from the backup bucket on first boot
A newly built server with an empty server directory SHALL fill that directory
from `lv-426-minecraft-bucket` before Minecraft starts for the first time. The
world, `server.properties`, whitelist, ops and ban lists SHALL come across
unchanged. Safety copies under any `_pre-` prefix SHALL NOT be restored.

#### Scenario: Fresh instance restores the world
- **WHEN** a new server instance boots and its server directory is empty
- **THEN** the contents of the backup bucket are copied into the server directory
- **AND** Minecraft starts only after the copy has completed successfully

#### Scenario: Restore fails
- **WHEN** the copy from the bucket fails
- **THEN** Minecraft is not started
- **AND** the failure is recorded in the instance's system log

#### Scenario: Existing data is not overwritten
- **WHEN** the instance reboots and its server directory already holds a world
- **THEN** no files are copied from the bucket

#### Scenario: Safety copies are skipped
- **WHEN** the bucket holds `_pre-rebuild/` or `_pre-upgrade/`
- **THEN** none of their objects appear in the restored server directory

### Requirement: Run the pinned game version
The server SHALL run the Minecraft version named in configuration, now
26.4.1. It SHALL use the jar from the restored server directory, under the
Java major version that release requires: 17 up to 1.20.4, 21 up to 1.21.11
and 25 for 26.x.

#### Scenario: Restored server reports the pinned version
- **WHEN** the restored server finishes starting
- **THEN** its log reports "Starting minecraft server version 26.4.1"
- **AND** the existing world loads without being converted or regenerated

#### Scenario: Java matches the version
- **WHEN** the server is configured for 26.4.1
- **THEN** it runs under Java 25
- **AND** configuring a version with no known Java mapping fails at plan time
