# Design

## Context

What's running now, as of 2026-12-22:

- **Server:** instance `i-0dea4ed5e9341bc50`, a t4g.medium (arm64) on Amazon Linux 2023. It has 2 vCPUs and 3.8 GB of RAM, and 17 GB of disk free.
- **Game:** Minecraft 1.16.5 on Corretto 11, with a 2 GB maximum heap.
- **World:** 945 MB, in `/opt/minecraft/server`.
- **Service:** run by the `minecraft.service` unit. Console commands reach it through a FIFO via `minecraft-cmd`. `minecraft-backup` syncs `/opt/minecraft/server` to the bucket root every 15 minutes and on stop. The sync adds and updates objects but never deletes them, because the instance role has no `s3:DeleteObject`.
- **Bootstrap:** `user-data.sh.tftpl` runs once per instance. It restores the bucket into an empty directory, skipping only `_pre-rebuild/*`. It installs `java-11-amazon-corretto-headless` regardless of version, and refuses to start unless `minecraft_server.<mc_version>.jar` is in the backup. `user_data_replace_on_change = false`, so changing the template doesn't replace the instance.
- **Java:** AL2023 arm64 offers Corretto 17, 21, 25, 26 and 27, but not 16.
- **Mojang manifest:**
  - Latest release: 26.4.1.
  - Java needed: 1.17.x needs 16 or newer, 1.18 to 1.20.4 need 17, 1.20.5 to 1.21.11 need 21, and 26.x needs 25.
- **Admin access:** SSM only, through the `lv426` profile with MFA. Port 25565 is the only port open to the internet.

See `proposal.md` for why the upgrade happens now. See `specs/` for the requirements.

## Goals / Non-Goals

**Goals:**
- Upgrade during one maintenance window. The owner approves the result before players see it.
- Keep the live 1.16.5 directory untouched on disk until approval. After cutover, keep it alongside the new one for a quick rollback.
- After cutover, Terraform and the backup describe the server exactly. A `-replace` rebuild must give the same 26.4.1 server.
- Make the procedure repeatable for future upgrades as a script, not a sequence of one-off commands.

**Non-Goals:**
- Modded or plugin servers such as Paper, Fabric or Geyser, and Bedrock clients.
- Changing gameplay settings in `server.properties`, beyond what the new version adds by itself.
- Making the instance bigger, unless the memory check after cutover fails. That would be raised with the owner, because t4g.large roughly doubles the instance cost.
- Turning on S3 versioning. The owner's earlier decision stands: use one-off safety copies.

## Decisions

### D1. Rehearse in place on the live instance, with the live server stopped

The rehearsal runs on the same instance, in `/opt/minecraft/rehearsal/`. That's outside `/opt/minecraft/server`, so the backup sync never uploads it. The live server stays stopped for the whole window. That frees the memory for conversion, and it means nothing is played in a world that's about to be replaced.

- *Alternative: a separate throwaway instance in its own workspace.* Rejected. It would need more Terraform, IAM and DNS work for a one-off job, and the same instance has disk and CPU to spare.
- *Alternative: rehearse while the live server keeps running, then redo the upgrade on the final data.* Rejected. It doubles the conversion work and gives two results to compare. A few hours' downtime on a family server is acceptable.

### D2. Step through milestone versions with `--forceUpgrade`

The chain is 1.16.5 → 1.17.1 → 1.18.2 → 1.20.4 → 1.21.11 → 26.4.1. That's the last release of each major format change: the 1.17 caves update, the 1.18 world-height change, the last Java 17 release, the last 1.x release on Java 21, and the target.

Each step:
1. starts the jar with `--forceUpgrade nogui` on the rehearsal directory;
2. waits for the conversion to finish and the server to log `Done (`;
3. sends `stop` and waits for the process to exit 0;
4. scans that step's log for `ERROR` and `WARN` lines that mention chunks, level data or player data;
5. records the region-file count and the directory size.

Any error stops the chain (see spec "A step reports errors").

- *Alternative: jump straight from 1.16.5 to 26.4.1.* Mojang's converter does support that. Steps were chosen because each one leaves a log and a measurement, so a problem shows up at the format change that caused it. That's what the owner asked for. It costs extra conversion time, and the rehearsal measures how much.

### D3. Java per step: Corretto 17, 21 and 25 side by side

Install `java-17`, `java-21` and `java-25-amazon-corretto-headless` next to 11, and call each by its full path under `/usr/lib/jvm/`, not by the `java` alternative. 1.17.1 runs on Java 17, because 16 isn't packaged and 1.17 accepts 16 or newer.

In Terraform, a `locals` map from supported `mc_version` to Java major version picks the package in `user-data`. A version that isn't in the map fails at plan time (spec "Java matches the version"). The map starts with just `1.16.5 = 11` and `26.4.1 = 25`, which keeps rollback possible.

- *Alternative: derive Java from the version number with regular expressions.* Rejected. It would be fragile across the 1.x to 26.x numbering change. An explicit map is short and easy to check.

### D4. Jar downloads are checked against Mojang's manifest

The upgrade script reads `version_manifest_v2.json`, then the version's own JSON. It downloads `downloads.server.url` and compares `sha1sum` with `downloads.server.sha1` before saving the jar as `minecraft_server.<ver>.jar`. A mismatch deletes the file and stops the script.

The download runs on the instance. It needs outbound HTTPS, which the default egress rule already allows.

### D5. The owner reaches the rehearsal through SSM port forwarding

The rehearsal's `server.properties` gets `server-ip=127.0.0.1` and `server-port=25566`, so it's never reachable from the internet, whatever the security group allows. The owner runs:

```
aws ssm start-session --profile lv426 --target <instance> \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=25566,localPortNumber=25565
```

They then join `localhost` from a current client. `online-mode` and the whitelist still apply. This uses the `session-manager-plugin` already in the Brewfile.

### D6. Cutover renames directories, then the backup root is mirrored once

On approval:
1. Move `/opt/minecraft/server` to `/opt/minecraft/server-1.16.5` and `/opt/minecraft/rehearsal` to `/opt/minecraft/server`. Restore the live `server-ip` and `server-port` values.
2. Rewrite the unit's `ExecStart` to use Java 25, the 26.4.1 jar and a 3 GB heap. This must match what Terraform renders.
3. Start the server and check it.

The backup sync never deletes. Files that the conversion removed or renamed would otherwise stay in the bucket root and come back on the next rebuild. So, as a one-off owner-confirmed step, the admin role runs `aws s3 sync /opt/minecraft/server s3://bucket --delete --exclude '_pre-*'`. The bucket root then exactly mirrors the 26.4.1 server. `_pre-upgrade/` keeps the full 1.16.5 copy.

- *Alternative: give the instance role `s3:DeleteObject`.* Rejected. The no-delete permission is what protects the backup from a misbehaving server.

### D7. Terraform follows the live server, proven by a rebuild

After cutover:
- `mc_version` becomes `26.4.1` and `java_xmx` becomes `3G`;
- the Java lookup from D3 is added;
- the restore exclude becomes `_pre-*`.

`terraform apply` changes `user_data` in place. The AWS provider stops and starts the instance to apply it, which works as a reboot test. Then `terraform apply -replace='module.ec2.aws_instance.ignore_ami[0]'` proves that a fresh instance restores and runs 26.4.1 on Java 25. This is the same check the modernise change used.

### D8. A repeatable script in the repo, run over SSM

`scripts/minecraft-upgrade.sh` follows the shell conventions: `set -euo pipefail`, log functions, `--dry-run`, and safe re-runs where each finished step is skipped. Its subcommands:

- `snapshot`
- `prepare-java`
- `fetch <ver>`
- `step <ver>`
- `rehearsal-start` and `rehearsal-stop`
- `rollback-test`
- `cutover`

It reaches the instance through the existing SSM RunShellScript helper, so nothing extra is installed or stored in the bucket. shellcheck checks it in pre-commit and CI.

## Risks / Trade-offs

- **[A step fails or corrupts chunks]** → The live directory and `_pre-upgrade/` are untouched. Fix or skip the step on a fresh copy of `_pre-upgrade/`, or abandon the upgrade and restart 1.16.5.
- **[26.4.1 doesn't accept `--forceUpgrade`]** → Check the jar's help output during `fetch`. If the flag is gone, run the last step as a normal start, which converts chunks lazily, and note that in the step log.
- **[Too little memory: 26.x on a 3 GB heap within 3.8 GB of RAM]** → Measure free memory and GC pauses during the rehearsal and for 30 minutes after cutover. If memory is short, ask the owner about t4g.large before going ahead.
- **[The window runs longer than expected]** → The rehearsal measures each step's time. The owner can stop between steps and restart 1.16.5 from the untouched live directory.
- **[Stale objects in the bucket root after conversion]** → The one-off `--delete` mirror in D6 removes them. The rebuild test in D7 checks file counts against the live server.
- **[Family members can't join on their old clients]** → The docs and the owner's message to the family explain choosing "Latest release" in the launcher. The 1.16.5 launcher installation becomes unnecessary.
- **[Terraform's `user_data` update restarts the instance]** → Run it inside the window, after cutover. The server unit is enabled and comes back on boot, which was proven in the earlier reboot test.

## Migration Plan

1. **Prepare, with no downtime:**
   - write the script, check it with shellcheck and run it with `--dry-run`;
   - install the extra Java versions;
   - download and verify the five jars into the rehearsal directory;
   - check that the jars' help output lists `--forceUpgrade`.
2. **Window start:**
   - the owner tells the family the server is down;
   - stop the server, which triggers its final backup;
   - stop the backup timer;
   - take the `_pre-upgrade/` copy and verify it.
3. **Rehearse:**
   - copy the live directory to the rehearsal directory;
   - run the steps in turn, with a log check after each;
   - rehearse the rollback on a scratch copy.
4. **Owner check:** start the rehearsal on 26.4.1 on the local-only port. The owner joins through port forwarding and approves or rejects.
5. **Reject:** start the live 1.16.5 server and the timer again, then delete the rehearsal directory. Nothing has changed for players.
6. **Approve:**
   - cut over and start 26.4.1;
   - check the server and its memory;
   - run the owner-confirmed `--delete` mirror;
   - start the timer again;
   - apply the Terraform change, then the rebuild test.
7. **Afterwards:**
   - keep `server-1.16.5/` on disk and `_pre-upgrade/` in S3 until the owner signs off. In practice, the D7 rebuild test replaced the instance and with it `server-1.16.5/`, so `_pre-upgrade/` is the rollback that remains;
   - after sign-off, delete them, with the owner confirming each deletion.

**Rollback after cutover:**
1. stop the server;
2. restore the bucket root from `_pre-upgrade/` using the admin role, after the owner confirms;
3. set `mc_version` back to 1.16.5 and `java_xmx` back to 2G;
4. replace the instance.

Anything played after the cutover is lost. The owner is told before the rollback runs.

## Open Questions

- How long each conversion step takes on 2 Graviton vCPUs. The rehearsal measures it, and the answer only affects window planning.
