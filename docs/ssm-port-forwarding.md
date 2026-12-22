# Reaching a private port through SSM

Some services on the server are deliberately not on the internet. Examples are
a Minecraft rehearsal on `127.0.0.1:25566`, or an admin console bound to
localhost. Session Manager can forward one of those ports to your Mac over the
same SSM channel used for shell access. No security group change is needed,
and nothing is exposed publicly.

```
Your Mac (localhost:<local-port>)
  │
  ▼
SSM Session Manager tunnel (HTTPS, IAM + MFA)
  │
  ▼
Instance, connecting to 127.0.0.1:<remote-port>
```

## Before you start

- **Plugin.** You need the Session Manager plugin for the AWS CLI. It's in the
  `Brewfile` (`brew bundle`). Check it with `session-manager-plugin --version`.
- **Login.** You need a working `lv426` login, which asks for an MFA code once
  every 4 hours. See [accounts and access](accounts-and-access.md).
- **Instance ID.** Get it from Terraform:
  `terraform -chdir=terraform/minecraft output -raw instance_id`.
- **Bind address.** The service on the instance must listen on `127.0.0.1` or
  on all addresses. The tunnel connects from the instance to itself.

## Open a tunnel

```sh
aws ssm start-session --profile lv426 --target <instance-id> \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=<remote-port>,localPortNumber=<local-port>
```

When it prints `Waiting for connections...`, the tunnel is up. Leave that
terminal open and connect to `localhost:<local-port>`. To close the tunnel,
press Ctrl-C.

To reach a host behind the instance instead, such as a database in the same
VPC, use `AWS-StartPortForwardingSessionToRemoteHost` and add `host=<address>`
to `--parameters`.

## Example: join a Minecraft server that isn't public

Used for the 26.4.1 upgrade rehearsal, which ran on `127.0.0.1:25566`:

1. Open the tunnel. Using local port 25565 means the client needs no port in
   the address:
   ```sh
   aws ssm start-session --profile lv426 --target <instance-id> \
     --document-name AWS-StartPortForwardingSession \
     --parameters portNumber=25566,localPortNumber=25565
   ```
2. In the Minecraft launcher, pick the version the server runs. Then go to
   **Multiplayer → Direct Connection** and enter `localhost`.
3. You see `Connection accepted for session [...]` in the tunnel terminal.
   The server's log records the login from `127.0.0.1`.

`online-mode` and the whitelist still apply through the tunnel, so only
whitelisted accounts get in.

If a real Minecraft server is already running on your Mac on port 25565, use
another local port and join `localhost:<that-port>`.

## Check a tunnel without a game client

A Minecraft status ping shows the version and player count:

```sh
scripts/mc-status.sh localhost 25565
```

For any other TCP service, `nc -z localhost <local-port>` checks that the
tunnel accepts connections.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `SessionManagerPlugin is not found` | Install the plugin with `brew bundle`. |
| Asked for an MFA code | The 4-hour role session ended. Enter a fresh code. |
| `TargetNotConnected` | The instance is stopped, or its SSM agent is offline. Run `aws ssm describe-instance-information`. |
| Tunnel opens, but the client can't connect | Nothing is listening on `<remote-port>` on the instance, or the service is bound to another address. On the instance, run `ss -ltn`. |
| `address already in use` | `<local-port>` is taken on your Mac. Pick another one. |
