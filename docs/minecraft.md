# Minecraft server

A small vanilla Java Edition server for friends and family ("dashwood").
Whitelist on, online mode on, survival, easy. A second, clean-install server
lives in `terraform/default-minecraft` (`mc-default.abcdevelopment.co.uk`);
it works the same way, with its own folder in the bucket.

**Connect to:** `mc.abcdevelopment.co.uk` (default port 25565).

## What runs where

| Item | Value |
| --- | --- |
| Code | `terraform/dashwood-minecraft`, HCP Terraform workspace `lv-426-dashwood-minecraft`. The bucket itself is in `terraform/aws`. |
| Game version | **26.4.1** (variable `mc_version`), upgraded from 1.16.5 on 2026-12-22. Players need "Latest release" in the launcher. |
| Instance | `lv426-minecraft`, t4g.medium (arm64), Amazon Linux 2023, Java 25 (Corretto, picked from `mc_version`), 3 GB heap, default VPC, eu-west-2a |
| Address | Elastic IP, with the A record `mc.abcdevelopment.co.uk` (TTL 300). Both survive rebuilds. |
| Firewall | Inbound TCP 25565 only. No SSH: there is no key pair and port 22 is closed. |
| Admin access | SSM Session Manager with the `lv426` profile |
| Server directory | `/opt/minecraft/server`, owned by the `minecraft` system user |
| Backup | `s3://lv-426-minecraft-bucket/servers/dashwood/`, a mirror of the server directory, synced every 15 min and on every clean stop. Each server has its own `servers/<name>/` folder and can reach only that. |

## How it boots

The first boot runs `terraform/dashwood-minecraft/templates/user-data.sh.tftpl` once:

1. It installs the Corretto version that `mc_version` needs (see
   `local.java_versions` in `main.tf`) and creates the `minecraft` user. The
   service calls that Java by its full path.
2. If `/opt/minecraft/server/server.properties` does not exist, it restores the
   server's bucket folder into the server directory, skipping every `_pre-*` safety copy. It never
   restores over an existing server.
3. It refuses to start unless `minecraft_server.<mc_version>.jar` and an
   accepted `eula.txt` came back from the bucket.
4. It installs and starts the systemd units:

   | Unit | Purpose |
   | --- | --- |
   | `minecraft.socket` | Console FIFO at `/run/minecraft/stdin` |
   | `minecraft.service` | The server. Restarts on crash. On stop it sends `stop`, then runs a final backup. |
   | `minecraft-backup.timer` / `.service` | Pauses saving, flushes, syncs to S3, resumes. Enabled only once the server has logged `Done`. |

Bootstrap output is in `/var/log/cloud-init-output.log` and the journal under the tag
`minecraft-bootstrap`.

## Everyday commands

Sign in first (see [accounts-and-access.md](accounts-and-access.md)):

```bash
export AWS_PROFILE=lv426
aws sts get-caller-identity            # MFA code if the session expired
cd terraform/dashwood-minecraft
terraform output                       # instance ID, IP, DNS name, SSM command
```

Shell on the server (needs `brew install --cask session-manager-plugin`):

```bash
aws ssm start-session --target "$(terraform output -raw instance_id)"
```

On the server (`sudo -i` first):

```bash
journalctl -u minecraft -f                    # live server log
minecraft-cmd "say hello"                     # any console command
minecraft-cmd "whitelist add <player>"
systemctl list-timers minecraft-backup.timer  # next backup
systemctl start minecraft-backup              # back up now
systemctl restart minecraft                   # restart (saves, backs up, starts)
```

From your Mac, without a shell session (`scripts/`, each has `--help`):

| Script | What it does |
|---|---|
| `scripts/ssm-run.sh '<command>'` | Runs one command on the server and prints the output. Also `--file` to run a local script there, and `--install` to copy a file there. |
| `scripts/mc-status.sh [host] [port]` | Shows the version and players online, with no game client. |
| `scripts/minecraft-audit.sh` | Lists the whitelist, ops, bans and access settings, plus recent joins, refusals and admin actions. Read-only. |
| `scripts/minecraft-backup-check.sh` | Compares the server with the bucket: files not yet backed up, and stale objects. `--delete-stale` removes the stale ones after you confirm. |
| `scripts/minecraft-drift-check.sh` | Compares the live systemd units with what the Terraform bootstrap would write. |
| `scripts/minecraft-power.sh status\|on\|off` | Turns the server off and on (see below). |
| `scripts/minecraft-export.sh [--world-zip] [DEST]` | Downloads a copy of the server from the backup (see below). |
| `scripts/minecraft-upgrade.sh` | Upgrades the game version (see below). Runs on the server. |

## Turning the server off and on

The server doesn't need to run when nobody plays. Turn it off between play
sessions or over holidays, and turn it back on when it's needed:

```bash
scripts/minecraft-power.sh status   # running or stopped, version, players online
scripts/minecraft-power.sh off      # refuses if anyone is online; saves, backs up, checks the backup, stops the instance
scripts/minecraft-power.sh on       # starts the instance and waits until players can join (about 2 minutes)
```

The address, `mc.abcdevelopment.co.uk`, and the IP stay the same. While the
server is off, you pay only for its 20 GB disk (about $1.90 a month) and the
Elastic IP (about $3.60 a month), instead of about $30 a month. Terraform
doesn't track whether the instance is running, so `terraform plan` stays clean
either way.

## Taking a copy of the server

To run the world on your own machine, in single-player, or on someone else's
server, download it from the backup. The server doesn't need to be running:

```bash
scripts/minecraft-export.sh --world-zip   # into ./tmp/minecraft-export (or give a folder)
```

- `server/` is the whole server: world, settings, whitelist, ops and jar. Run
  it with Java 25 (`brew install --cask corretto@25`):
  `java -Xmx3G -jar minecraft_server.26.4.1.jar nogui`, then join `localhost`.
- `world-<version>-<date>.zip` holds the world plus whitelist, ops and
  settings. Use it for a host's "world upload". For single-player, unzip it and
  move `world/` into `~/Library/Application Support/minecraft/saves/`. The
  other server or client needs the same game version or newer.

The copy is the last backup. Backups run every 15 minutes while the server
runs, and when it stops. Play only one copy at a time: worlds drift apart and
can't be merged. To make a local copy the real one again, stop the cloud
server, take a `_pre-*` safety copy (see Backups), sync the folder back into
the bucket from an admin session, then rebuild the instance (see Rebuilding the
server). Turning the stopped server back on isn't enough: it keeps its own
disk, and its next backup would overwrite your copy in the bucket.

To run a copy without Terraform, in single-player, on a home or local server,
or with a hosting company, see [minecraft-restore.md](minecraft-restore.md).

## Backups

The bucket mirrors the server directory, so it is not a set of dated
snapshots:
- Files deleted on the server stay in the bucket. Backups never delete.
- There is no versioning, by choice. A bad world uploaded by a backup
  overwrites the good one, so take a copy before anything risky (see below).
- The server's role can read and write the bucket but not delete from it.

One-off copy before risky work, such as an upgrade:

```bash
S=s3://lv-426-minecraft-bucket/servers/dashwood
aws s3 sync $S/ $S/_pre-<reason>-<date>/ --exclude '_pre-*'
```

## Rebuilding the server

The server is disposable. The world lives in the bucket.

```bash
# on the server: make sure the latest world is in the bucket
systemctl stop minecraft            # stops cleanly, then backs up

# locally
eval "$(aws configure export-credentials --profile lv426 --format env)"
terraform apply -replace='module.ec2.aws_instance.ignore_ami[0]'
```

The new instance keeps the same Elastic IP and DNS name. It restores from the
bucket and starts within about 2 minutes. A rebuild also picks up the latest
Amazon Linux 2023 image (the AMI is otherwise pinned with `ignore_ami_changes`).

## Upgrading the game version

A world upgrade is one-way: once a newer version opens it, older versions can't.
`scripts/minecraft-upgrade.sh` does the upgrade on a copy and leaves the live
world untouched until the owner has walked around the result. It runs on the
server as root. Install it, then call it, over SSM:

```sh
scripts/ssm-run.sh --install scripts/minecraft-upgrade.sh /usr/local/sbin/minecraft-upgrade
scripts/ssm-run.sh 'minecraft-upgrade status'
scripts/ssm-run.sh --timeout 10800 'minecraft-upgrade step 1.17.1'   # long steps
```

`scripts/ssm-run.sh` sends one shell command over SSM Run Command and prints
the output. It finds the instance from the Terraform output, or you can set
`INSTANCE`. See `--help`.
Every subcommand takes `--dry-run`, and every step can be re-run safely: a
finished step is skipped.

**Before the window** (server stays up):

| Command | What it does |
|---|---|
| `prepare-java` | Installs Corretto 17, 21 and 25 next to 11; keeps 11 as the default `java` |
| `fetch <ver>` | Downloads a server jar from Mojang, checks its SHA-1 against Mojang's manifest, and checks it accepts `--forceUpgrade` |

**In the window** (server down; tell the family first):

1. `systemctl stop minecraft.service minecraft-backup.timer`. The stop runs a
   final backup.
2. `snapshot`: copies the server to `s3://lv-426-minecraft-bucket/servers/dashwood/_pre-upgrade/`
   and checks object count and bytes match.
3. `rehearsal-copy`: copies the server to `/opt/minecraft/rehearsal`, on
   `127.0.0.1:25566` only.
4. `step <ver>` for each of 1.17.1, 1.18.2, 1.20.4, 1.21.11 and 26.4.1, in
   order. Each converts every chunk (`--forceUpgrade`) on the Java that version
   needs, stops cleanly and checks the log. An ERROR line stops the sequence.
   Logs go to `/opt/minecraft/upgrade-logs/`.
5. `rollback-test`: restores `_pre-upgrade/` into a scratch directory and proves
   1.16.5 still opens it.
6. `rehearsal-start`: runs the upgraded copy for the owner to check.

**Joining the rehearsal.** It's never on the internet. Open a tunnel from your
Mac, then in a current Minecraft client join `localhost`. See
[SSM port forwarding](ssm-port-forwarding.md) for prerequisites and
troubleshooting. `scripts/mc-status.sh localhost` checks it without a client.

```sh
aws ssm start-session --profile lv426 --target <instance-id> \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=25566,localPortNumber=25565
```

**Then either:**
- **Reject:** `rehearsal-stop`, then `systemctl start minecraft.service
  minecraft-backup.timer`. Players see the old server, unchanged.
- **Approve:** `rehearsal-stop`, then `cutover`. The old directory becomes
  `/opt/minecraft/server-1.16.5`, the rehearsal becomes the live server, and
  the unit switches to the new Java, jar and heap. Then mirror the server's bucket folder
  once from an admin session, because the instance can't delete objects:
  `aws s3 sync /opt/minecraft/server s3://lv-426-minecraft-bucket/servers/dashwood/ --delete --exclude '_pre-*'`.
  Finally bring Terraform's `mc_version` in line and do a rebuild test (see
  Rebuilding the server).

**Adding a version to Terraform.** `mc_version` only accepts releases listed in
`local.java_versions` in each server stack's `main.tf`, each mapped to the Java
major version it needs (from `javaVersion.majorVersion` in Mojang's version
JSON). Add the new release there, then set `mc_version`. Any other value fails
at plan time.

**Players** must use the matching client: in the launcher, play "Latest
release". An older client is refused with an "outdated" message.

**Rolling back after cutover** loses anything played since. Stop the server,
copy `_pre-upgrade/` back over the server's folder from an admin session, set
`mc_version` back to the old version (it needs a `local.java_versions` entry),
and replace the instance. Keep `_pre-upgrade/` until the owner signs off, then
delete it. A rebuild test replaces the instance, so `_pre-upgrade/` is the only
rollback that counts.

The 1.16.5 to 26.4.1 upgrade was signed off on 2026-12-22 and its
`_pre-upgrade/` copy was deleted, so there is no rollback to 1.16.5 any more.

## Rolling back to the old server

Until cutover is signed off, the 2020 server `mc-public` (Ubuntu 16.04) is
stopped, not deleted, and its disk is also in snapshot
`mc-public-pre-rebuild-2026-12-22`. To fall back:
1. Stop the new instance.
2. Start `mc-public`. It gets a new public IP, so point the `mc` record at it
   by hand.

After cutover that path is gone, and the rollback is a rebuild from the bucket.
