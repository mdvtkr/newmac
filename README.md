# newmac

Sets up a new MacBook. Open Terminal and run:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mdvtkr/newmac/main/install.sh)"
```

Do not prefix it with `sudo`; it asks for your password itself.

Works on both Apple chip and Intel Macs; the script detects which one it is on.

It will:

1. Turn on tap to click, the fastest key repeat and the shortest repeat delay
2. Stop the Mac from sleeping, even with the lid closed
3. Install Homebrew if missing, then run `brew update` and `brew upgrade`
4. Install Google Chrome, Karabiner-Elements, BetterDisplay, AlDente, Tailscale,
   AppCleaner (needs macOS 15 or later) and Naver Whale (with hardware acceleration off)
5. Open the apps that need permissions, so you can approve them
6. Open the FileZilla download page (FileZilla is not in Homebrew)

It ends with a report of what was installed, already there, skipped or failed.

Apps already in `/Applications` are skipped, so it is safe to run again.

If a Homebrew step fails, the script looks for the reason. It fixes what it safely can
(lost connection, another Homebrew process running, expired password, bad download, missing
Command Line Tools, Homebrew folders owned by root) and tries again. Otherwise the report shows the reason. Homebrew's output
is saved in `~/Library/Logs/newmac-install.log`.

To add an app, add a `"cask|App Name"` line to `APPS` in `install.sh`.

## OpenCore Legacy Patcher (OCLP)

On Intel Macs the script asks whether to install OCLP, which runs newer macOS on
Macs Apple no longer updates. The default is no. Only the app is installed; it does
not patch anything until you open it and choose to. Back up your Mac first.

## Sleep

The no-sleep setting also applies on battery, so a closed MacBook keeps running,
gets warm and drains. Do not put it in a bag while it is on. To allow sleep again
(this sets idle sleep to 10 minutes):

```sh
sudo pmset -a disablesleep 0 && sudo pmset -a sleep 10
```

## Intel Macs

Homebrew's official installer no longer supports Intel, so the script installs
Homebrew from git into `/usr/local`. This needs Apple's Command Line Tools, which
the script installs first if they are missing. Homebrew plans to stop running on Intel in or after
September 2027.
