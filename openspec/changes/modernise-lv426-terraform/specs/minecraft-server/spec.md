# Spec Delta

## Purpose

Runs the family Minecraft Java Edition server on AWS. The server can be rebuilt
at any time from its S3 backup, keeps that backup current, and can be reached
by whitelisted players and, for admin, through SSM only.

## ADDED Requirements

### Requirement: Restore from the backup bucket on first boot
A newly built server with an empty server directory SHALL fill that directory
from `lv-426-minecraft-bucket` before Minecraft starts for the first time. The
world, `server.properties`, whitelist, ops and ban lists SHALL come across
unchanged.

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

### Requirement: Run the pinned game version
The server SHALL run the Minecraft version named in configuration, initially
1.16.5. It SHALL use the jar from the restored server directory, under a
Java runtime that version supports.

#### Scenario: Restored server reports the pinned version
- **WHEN** the restored server finishes starting
- **THEN** its log reports "Starting minecraft server version 1.16.5"
- **AND** the existing world loads without being converted or regenerated

### Requirement: Run as a supervised service
Minecraft SHALL run as an unprivileged service account under the operating
system's service manager. It SHALL start at boot and restart after a crash.

#### Scenario: Crash recovery
- **WHEN** the Minecraft process exits unexpectedly
- **THEN** the service manager restarts it

#### Scenario: Clean shutdown
- **WHEN** the instance is stopped or the service is stopped
- **THEN** Minecraft is asked to save and stop before the process ends

### Requirement: Keep the backup current
The server SHALL copy its server directory to `lv-426-minecraft-bucket` at a
fixed interval (default 15 minutes) and after every clean stop. Files deleted
on the server SHALL NOT be deleted from the bucket.

#### Scenario: Periodic backup
- **WHEN** the backup interval elapses while the server is running
- **THEN** new and changed files in the server directory are uploaded to the bucket

#### Scenario: Backup on stop
- **WHEN** the Minecraft service stops cleanly
- **THEN** a final upload to the bucket runs after the world is saved

### Requirement: Protect the backup bucket
The backup bucket SHALL be managed by Terraform without being recreated. It
SHALL block all public access and encrypt objects at rest. Terraform SHALL
refuse to destroy it.

#### Scenario: Accidental destroy
- **WHEN** a plan would destroy or replace the backup bucket
- **THEN** Terraform fails the plan instead of proceeding

### Requirement: Players connect by DNS name
The server SHALL have a static public IPv4 address that survives stop/start and
rebuilds of the instance. A DNS name in the abcdevelopment.co.uk zone SHALL
resolve to it. Only the Minecraft port (TCP 25565) SHALL be reachable from the
internet.

#### Scenario: Whitelisted player joins
- **WHEN** a whitelisted player connects to the DNS name on port 25565
- **THEN** the player joins the restored world

#### Scenario: Non-whitelisted player
- **WHEN** a player not on the whitelist connects
- **THEN** the server refuses the connection

#### Scenario: Instance replaced
- **WHEN** the instance is rebuilt
- **THEN** the DNS name and public address stay the same

### Requirement: Admin access through SSM only
Shell access SHALL be available only through AWS Systems Manager Session
Manager to callers with the IaC role. The instance SHALL have no SSH key pair,
and inbound port 22 SHALL be closed.

#### Scenario: Admin opens a session
- **WHEN** an operator with the `lv426` profile runs `aws ssm start-session` against the instance
- **THEN** a shell session opens on the instance

#### Scenario: SSH attempt
- **WHEN** anyone connects to port 22 on the public address
- **THEN** the connection is not accepted

### Requirement: Least-privilege instance permissions
The instance SHALL hold only the permissions it needs: read and write on the
backup bucket and the standard SSM agent permissions. It SHALL have no other
AWS access.

#### Scenario: Instance tries another bucket
- **WHEN** a process on the instance tries to read an S3 bucket other than the backup bucket
- **THEN** AWS denies the request
