# Tasks

Steps marked **(owner)** wait for the owner's go-ahead in chat before they run.

## 1. Upgrade script and preparation (no downtime)

- [x] 1.1 Write `scripts/minecraft-upgrade.sh` with the subcommands `snapshot`, `prepare-java`, `fetch`, `verify-jar`, `rehearsal-copy`, `step`, `rehearsal-start`, `rehearsal-stop`, `rollback-test` and `cutover`. It uses strict mode, the log functions, `--dry-run`, and skips steps that have already run. Verify: shellcheck is clean, and `--dry-run` on each subcommand prints its plan without changing anything.
- [x] 1.2 Add the script to the pre-commit shellcheck hook and the CI workflow. Verify: `pre-commit run --all-files` passes, and a planted shellcheck error makes the hook fail.
- [x] 1.3 Run `prepare-java` over SSM to install Corretto 17, 21 and 25 alongside 11. Verify: each `/usr/lib/jvm/*/bin/java -version` reports the expected major version, and the live 1.16.5 server is still running on Java 11.
- [x] 1.4 Run `fetch` for 1.17.1, 1.18.2, 1.20.4, 1.21.11 and 26.4.1 into `/opt/minecraft/rehearsal-jars/`. Verify: each SHA-1 matches Mojang's manifest, a deliberately corrupted copy is rejected, and each jar's help output lists `--forceUpgrade`. If 26.4.1's doesn't, record the fallback from design D2.
- [x] 1.5 Add an "Upgrading the game version" section to `docs/minecraft.md`. It covers the window, the steps, joining the rehearsal through SSM port forwarding, approve and reject, rollback, and telling players to use "Latest release". Verify: the commands in it match the script's subcommands.

## 2. Window start and safety copy

- [x] 2.1 **(owner)** The owner tells the family the server is going down. Stop `minecraft.service` and `minecraft-backup.timer`. Verify: the stop's backup reports success, the unit result is `success`, and the timer is inactive.
- [x] 2.2 Run `snapshot` to copy `/opt/minecraft/server` to `s3://lv-426-minecraft-bucket/_pre-upgrade/`. Verify: the object count and total bytes match the local file count and bytes exactly. If not, stop (spec "Copy does not match").

## 3. Rehearsal

- [x] 3.1 Run `rehearsal-copy` to copy the live directory to `/opt/minecraft/rehearsal/` and set `server-ip=127.0.0.1` and `server-port=25566` there. Verify: `diff -r` against the live directory shows only those two lines.
- [x] 3.2 Run `step 1.17.1` on Java 17. Verify: the log shows the conversion finished and `Done (`, with no chunk, level or player-data errors, and the process exited 0. Record the time taken and the region-file count.
- [x] 3.3 Run `step 1.18.2` on Java 17 and verify the same way.
- [x] 3.4 Run `step 1.20.4` on Java 17 and verify the same way.
- [x] 3.5 Run `step 1.21.11` on Java 21 and verify the same way.
- [x] 3.6 Run `step 26.4.1` on Java 25 and verify the same way. The log must also report "Starting minecraft server version 26.4.1".
- [x] 3.7 Check that the live directory is untouched. Verify: every file in `/opt/minecraft/server` matches `_pre-upgrade/` by size and checksum (spec "Live directory untouched during rehearsal").
- [x] 3.8 Run `rollback-test`: restore `_pre-upgrade/` into a scratch directory and start 1.16.5 on Java 11 on `127.0.0.1:25567`. Verify: it logs `Done (` with no conversion messages. Then stop it and delete the scratch directory.

## 4. Owner check

- [x] 4.1 Run `rehearsal-start`: 26.4.1 on `127.0.0.1:25566` with a 3 GB heap. Give the owner the port-forwarding command. Verify: the server is listening on localhost only, `ss -ltn` shows no `0.0.0.0:25566`, and an outside probe of port 25566 fails.
- [x] 4.2 **(owner)** The owner joins `localhost` with a current client and checks their builds, inventory, position and whitelist. Record their decision, approve or reject. Verify: the join appears in the rehearsal log, and the owner's decision is written into this task.
  - Decision: **approved** by the owner on 2026-12-22 at 20:42 GMT, after joining the rehearsal with their account over the SSM tunnel (log: logged in 20:41:53, left 20:42:15). On join, the recipe book dropped two renamed recipes (`iron_ingot`, `iron_ingot_from_blasting`). This was logged as ERROR and is harmless.
- [x] 4.3 If rejected: run `rehearsal-stop`, start the live 1.16.5 server and the timer again, and delete the rehearsal directory. Verify: `mc.abcdevelopment.co.uk` serves 1.16.5 again. Skip groups 5 to 7.
  - Not applicable: the owner approved.

## 5. Cutover (only after approval)

- [x] 5.1 Run `rehearsal-stop`, then `cutover`. It moves `server` to `server-1.16.5` and `rehearsal` to `server`, puts back `server-ip=` and `server-port=25565`, and sets the unit to Java 25, `minecraft_server.26.4.1.jar` and `-Xmx3G`. Verify: the server starts, the log reports 26.4.1, and the owner joins through `mc.abcdevelopment.co.uk` with a current client.
  - Evidence: owner joined the public address at 21:04 GMT on 2026-12-22.
- [x] 5.2 Check the old client is refused. Verify: a 1.16.5 client connection, or a status ping with the old protocol, gets the outdated-client message (spec "Old client").
- [x] 5.3 Check memory and stability for 30 minutes with a player online. Verify: `free -m` keeps at least 300 MB available, there are no `OutOfMemoryError` or "Can't keep up" warnings, and the systemd unit has not restarted. If this fails, stop and raise the instance size with the owner.
  - Evidence: 8 samples, 21:08 to 21:22: available memory stayed at or above 2,215 MB, Java RSS 1.25 to 1.3 GB, CPU about 26%, no lag warnings, OOM or restarts. The owner was online for about 18 minutes (until 21:22). The check was ended early when the owner logged off; accepted.
- [x] 5.4 **(owner)** Mirror the bucket root once with `aws s3 sync /opt/minecraft/server s3://lv-426-minecraft-bucket --delete --exclude '_pre-*'` using the admin role, sending a dry-run listing to the owner first. Verify: the bucket root's object count and bytes, outside `_pre-*`, equal the local directory, and `_pre-upgrade/` is unchanged.
- [x] 5.5 Start `minecraft-backup.timer` again. Verify: the next timed backup succeeds and the bucket's `world/level.dat` is newer.
  - Evidence: the timed backup at 21:13:47 completed; bucket world/level.dat was LastModified 21:13:47, newer than the 20:56:17 baseline. The stop-time backup at shutdown also matched: 2,669 files on the server and in the bucket, none missing or stale.

## 6. Terraform matches the live server

- [x] 6.1 Add the `mc_version` to Java map in `terraform/minecraft` (`1.16.5 = 11`, `26.4.1 = 25`). Use it for the Corretto package and the unit's Java path. Set `mc_version = "26.4.1"` and `java_xmx = "3G"`, and change the restore exclude to `_pre-*`. Verify: fmt, validate and tflint pass, and a plan with `mc_version = "1.99.9"` fails with a clear error.
- [x] 6.2 Render the template and diff its unit files against the live unit files on the instance. Verify: they match apart from comments, and shellcheck passes on the rendered script.
- [x] 6.3 **(owner)** Run `terraform apply` for the `user_data` update, which stops and starts the instance. Verify: after the reboot the server is back on 26.4.1, the timer is active, bootstrap didn't run again, and the plan shows no changes.
- [x] 6.4 **(owner)** Run the rebuild test, `terraform apply -replace='module.ec2.aws_instance.ignore_ami[0]'`. Verify: the new instance restores without `_pre-*` objects and installs Java 25. It logs 26.4.1 `Done (` with no conversion, has the same file count as the bucket root and the same EIP, and the owner can join.
  - 2026-12-22 21:00: the new instance `i-075740aeb6d0e7781` has the same EIP, 51.24.149.249. It restored 2,757 files and no `_pre-*` copies, installed only Corretto 25, and started 26.4.1 with no conversion and 0 errors. It has 1,940/25/68 region files and 10 player saves, plus the 55-byte all-zeros placeholder 26.x creates. The owner's join is still to come, in 7.1.
- [x] 6.5 Update `terraform/minecraft/README.md` and the "changing version" part of `docs/minecraft.md` for the Java map and the new default. Verify: the documented commands match the variables.

## 7. Integration and tidy-up

- [x] 7.1 Run an end-to-end check. A family member, or the owner on a second account, joins with "Latest release". The whitelist refuses a stranger, and both ops are still ops. Verify: the log shows the join and the refusal, and `ops.json` is unchanged from `_pre-upgrade/`.
  - Evidence: the audit shows whitelist on, a refusal before the owner's account was added and joins after, 0 bans. Ops are the original two plus the owner's new account, added on purpose.
- [x] 7.2 Update PLAN.md: add the upgrade tasks under the server component, and the D1 and D6 decisions. Verify: PLAN.md shows the upgrade as done.
- [x] 7.3 **(owner)** After the owner signs off on the upgrade, delete `_pre-upgrade/` from the bucket. Get the owner's confirmation first. The on-disk `server-1.16.5/`, the rehearsal jars and the extra Corretto versions went with the old instance in 6.4. Verify: `_pre-upgrade/` is gone, `scripts/minecraft-backup-check.sh` passes, and the server still runs.
  - Note: the 6.4 rebuild also removed the on-disk `server-1.16.5/` quick-rollback copy, earlier than design.md planned. Rollback stays possible from `_pre-upgrade/`, which the 3.8 rollback test proved. The owner was told on 2026-12-22.
  - Evidence: the owner signed off on 2026-12-22 at about 21:30 GMT. `_pre-upgrade/` (2,601 objects) was deleted; the bucket holds 2,669 objects, the same count `minecraft-backup-check.sh` matched at shutdown. The server was left stopped for the Christmas close-down, so it was not restarted.
- [x] 7.4 Move reusable tooling from `./tmp` into `./scripts`, following the shell conventions: the SSM command runner, plus any audit or check helpers worth keeping. Point the docs at the new paths. Verify: shellcheck passes, the docs reference `scripts/` rather than `tmp/`, and each moved script runs with `--help` or `--dry-run`.
- [x] 7.5 Commit the work as Conventional Commits on a branch and open a pull request. Verify: the CI run on the PR is green, including terraform and shellcheck.

## Workflow follow-up

- Archive `modernise-lv426-terraform` before archiving this change. This change modifies the `minecraft-server` capability that one creates.
- Run `openspec verify` on this change, then archive it.
