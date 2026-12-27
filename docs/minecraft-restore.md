# Running a copy of the dashwood world

This guide is for anyone who has a copy of the dashwood world and wants to play
it **without** the cloud server or Terraform. It covers three ways to do that:

1. [Single-player](#1-single-player), on your own computer.
2. [Your own server](#2-your-own-server), on a Mac, a Linux box or a Windows
   PC at home, so friends can join.
3. [A hosting company](#3-a-hosting-company) that offers a "world upload".

To put a copy back on the cloud server, see [minecraft.md](minecraft.md)
instead. That path needs the AWS admin login.

## What you need

- **The world zip**, for example `dashwood-world-26.4.1-20261227.zip`. The
  number after `world-` is the game version and the last part is the date the
  copy was taken. The owner makes it with
  `scripts/minecraft-export.sh --world-zip` and shares it, for example through
  Dropbox.
- **Minecraft Java Edition 26.4.1 or newer.** A newer version opens the world
  and upgrades it. An older version can't open it. The upgrade only goes one
  way, so keep the original zip.
- **Java 25** to run a server. You don't need it for single-player, because
  the Minecraft launcher brings its own Java.

The zip holds:

| File | What it is |
|---|---|
| `world/` | The world itself |
| `whitelist.json` | Players allowed to join the server |
| `ops.json` | Players who can run admin commands |
| `server.properties` | Server settings: survival, easy, whitelist on, online mode on, port 25565 |

The zip doesn't contain the server program (the `.jar` file). Step 2 below
shows how to download it.

### Check the download

If the person who shared the zip gave you a checksum, compare it with yours:

```bash
shasum -a 256 dashwood-world-26.4.1-20261227.zip               # macOS and Linux
certutil -hashfile dashwood-world-26.4.1-20261227.zip SHA256   # Windows
```

You can also test the zip without unpacking it: `unzip -tq <zip>` should
print `No errors detected`.

## 1. Single-player

1. Unzip the file.
2. Rename the `world` folder to something you'll recognise, such as `dashwood`.
3. Move that folder into your Minecraft `saves` folder:

   | System | `saves` folder |
   |---|---|
   | macOS | `~/Library/Application Support/minecraft/saves/` |
   | Windows | `%APPDATA%\.minecraft\saves\` |
   | Linux | `~/.minecraft/saves/` |

4. Start the launcher, choose **Latest release** (or 26.4.1), then
   **Singleplayer**. The world is in the list.

The other three files don't matter in single-player.

## 2. Your own server

These steps run a server on a computer you control. Players on the same home
network can join straight away. Players elsewhere need the extra step in
[Letting friends join from outside](#letting-friends-join-from-outside).

The server needs about 3 GB of free memory and a few GB of disk.

### Install Java 25

| System | How |
|---|---|
| macOS (Homebrew) | `brew install --cask corretto@25` |
| Any system | Download the Java 25 installer from [Adoptium](https://adoptium.net/) (Temurin) or [Amazon Corretto](https://aws.amazon.com/corretto/) |
| Linux | Your distribution's package if it has Java 25; otherwise one of the above |

Check it worked: `java -version` should print version `25`.

### Set up the folder

```bash
mkdir dashwood-server && cd dashwood-server
unzip ~/Dropbox/dashwood-world-26.4.1-20261227.zip   # use the path to your zip
```

You now have `world/`, `whitelist.json`, `ops.json` and `server.properties` in
the folder.

### Download the server program

The simplest way is the official download page,
<https://www.minecraft.net/en-us/download/server>. It always offers the latest
release, which is fine as long as it is 26.4.1 or newer. Save the `.jar` into
the server folder.

To get exactly 26.4.1 instead, and check that the download is genuine, run
this in the server folder (macOS or Linux; needs `curl` and `jq`):

```bash
V=26.4.1
URL=$(curl -s https://piston-meta.mojang.com/mc/game/version_manifest_v2.json \
  | jq -r --arg v "$V" '.versions[] | select(.id==$v) | .url')
read -r JAR SHA < <(curl -s "$URL" | jq -r '.downloads.server | "\(.url) \(.sha1)"')
curl -so "minecraft_server.$V.jar" "$JAR"
echo "$SHA  minecraft_server.$V.jar" | shasum -a 1 -c   # must print OK
```

### Accept the licence and start it

Minecraft won't run a server until you accept its licence, the
[Minecraft EULA](https://aka.ms/MinecraftEULA). Read it, then:

```bash
echo "eula=true" > eula.txt
java -Xmx3G -jar minecraft_server.26.4.1.jar nogui
```

Use the name of the jar you downloaded. The first start takes a minute or two.
It's ready when the log says `Done`. In the launcher, choose **Multiplayer**,
then **Direct Connection**, and join:

- `localhost` from the same computer
- the computer's local IP address (for example `192.168.1.20`) from another
  device on the same network

### Let yourself in

The whitelist is on, so only the players in `whitelist.json` can join. If
you're not on it, type this into the server's console (the window where it's
running), using your Minecraft username:

```text
whitelist add <your-username>
op <your-username>
```

`op` gives you admin commands. Remove anyone you don't want with
`whitelist remove <name>` and `deop <name>`.

### Stop it safely

Type `stop` in the console. That saves the world before the program exits.
Closing the window or turning the computer off can lose recent play.

To back up your copy, stop the server and copy the `world` folder somewhere
safe.

### Letting friends join from outside

Players outside your home network need to reach port **25565** on your
computer. Usually that means:

1. Giving the server computer a fixed local IP address in your router.
2. Forwarding TCP port 25565 in your router to that address.
3. Telling friends your public IP address. A search for "what is my IP" shows
   it. Many home connections change their public IP from time to time.

The steps vary by router; search for your router model plus "port forwarding".
Opening a port puts the server on the internet, so keep the whitelist on.

### Keep it running on Linux (optional)

To start the server at boot and restart it if it crashes, run it as a systemd
service. As root, create a user and move the folder:

```bash
useradd --system --home /opt/minecraft --shell /usr/sbin/nologin minecraft
mkdir -p /opt/minecraft && mv dashwood-server /opt/minecraft/server
chown -R minecraft:minecraft /opt/minecraft
```

Then create `/etc/systemd/system/minecraft.service`:

```ini
[Unit]
Description=Minecraft server
After=network-online.target
Wants=network-online.target

[Service]
User=minecraft
WorkingDirectory=/opt/minecraft/server
ExecStart=/usr/bin/java -Xmx3G -jar minecraft_server.26.4.1.jar nogui
Restart=on-failure
# Java exits with 143 when systemd stops it; the server saves on the way out
SuccessExitStatus=143

[Install]
WantedBy=multi-user.target
```

Check that `/usr/bin/java` is Java 25 (`readlink -f "$(command -v java)"`),
or put the full path to Java 25 there. Then:

```bash
systemctl daemon-reload
systemctl enable --now minecraft
journalctl -u minecraft -f     # watch the log
```

This service has no console, so to add players, stop the service, edit
`whitelist.json` by hand or start the server once in a terminal, then start
the service again.

## 3. A hosting company

Most Minecraft hosts have a "world upload" or "import world" option in their
control panel. Before you upload:

1. Set the host's server to **Java Edition 26.4.1** or newer (not Bedrock).
2. Upload the zip, or the `world` folder if the host wants a folder.
3. If the host lets you upload files, also copy `whitelist.json`, `ops.json`
   and `server.properties` into the server folder. Otherwise, set the
   whitelist and difficulty in the host's panel.

## Problems

| What you see | What to do |
|---|---|
| "Outdated client" or "Outdated server" when joining | Make the launcher version match the server: choose **Latest release** or the same version number. |
| `UnsupportedClassVersionError` when the server starts | Java is too old. Install Java 25 and check `java -version`. |
| "You are not white-listed on this server" | Add yourself with `whitelist add <name>` in the console. |
| The server stops straight away and mentions the EULA | Create `eula.txt` with `eula=true` in it (see above). |
| Friends outside your home can't connect | Check the port forwarding and your public IP address. Test from your phone on mobile data, not home Wi-Fi. |
| The world looks reset or empty | The server made a new world. Check that the folder is called `world` and sits next to `server.properties`, and that `level-name=world` is in `server.properties`. |

## Only play one copy at a time

Each copy carries on separately. Two copies of a world can't be merged later,
so decide which one is the "real" world before people start building in a
copy. To bring a copy back to the cloud server, give it to the owner. The steps
are in [minecraft.md](minecraft.md).
