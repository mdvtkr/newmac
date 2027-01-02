# newmac

Sets up a new MacBook. Open Terminal and run:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mdvtkr/newmac/main/install.sh)"
```

Do not prefix it with `sudo`; it asks for your password itself.

Works on both Apple chip and Intel Macs; the script detects which one it is on.

It will:

1. Turn on tap to click, the fastest key repeat and the shortest repeat delay
2. Stop the Mac from sleeping, even with the lid closed, and turn on Wake on LAN
3. Install Homebrew if missing, then run `brew update` and `brew upgrade`
4. Install Google Chrome, Karabiner-Elements, BetterDisplay, AlDente, Tailscale,
   AppCleaner (needs macOS 15 or later), Naver Whale (with hardware acceleration off),
   Visual Studio Code and Fork (a Git app)
5. Install the command line tools Claude Code (`claude`) and Antigravity CLI (`agy`),
   then apply the [CliAgentTheme](https://github.com/mdvtkr/CliAgentTheme) color theme to both
   and stop Claude Code adding lines about AI to commit messages and pull requests
6. Add the aliases in `profile` to `~/.zprofile` and set the history size in `~/.zshrc`
   (both go in `~/.bash_profile` if the default shell is bash)
7. Clear the Dock down to Finder, Launchpad (called Apps on macOS 26), Google Chrome,
   Visual Studio Code, Terminal, App Store, System Settings, Downloads and Trash, and
   hide recent apps
8. On Intel Macs with Turbo Boost, install Turbo Boost Switcher to keep Turbo Boost off
9. Open the newly installed apps that need permissions, so you can approve them
10. Open the FileZilla download page (FileZilla is not in Homebrew)

It ends with a report of what was installed, already there, skipped or failed.

Apps already in `/Applications` are skipped, so it is safe to run again.

If a Homebrew step fails, the script looks for the reason. It fixes what it safely can
(lost connection, another Homebrew process running, expired password, bad download, missing
Command Line Tools, Homebrew folders owned by root) and tries again. Otherwise the report shows the reason. Homebrew's output
is saved in `~/Library/Logs/newmac-install.log`.

To add an app, add a `"cask|App Name"` line to `APPS` in `install.sh`.
For a command line tool, add a `"cask|command|Name"` line to `CLIS`.

To change the shell aliases, edit `profile` and run the script again. In each shell file it
only replaces its own part, between the `newmac profile` marker lines, and saves the previous
version next to it with `.newmac-backup` added to the name. This repo is public, so keep
passwords and keys out of `profile`.

## OpenCore Legacy Patcher (OCLP)

On Intel Macs the script asks whether to install OCLP, which runs newer macOS on
Macs Apple no longer updates. The default is no. Only the app is installed; it does
not patch anything until you open it and choose to. Back up your Mac first.

## Dock

The Dock is cleared only the first time, so running the script again keeps icons you
added since. Open apps still show in the Dock while they run. To get the old Dock back:

```sh
defaults import com.apple.dock ~/Library/Preferences/newmac-dock-backup.plist && killall Dock
```

To clear it again, delete that backup file and run the script.

## Sleep

The no-sleep setting also applies on battery, so a closed MacBook keeps running,
gets warm and drains. Do not put it in a bag while it is on. To allow sleep again
(this sets idle sleep to 10 minutes):

```sh
sudo pmset -a disablesleep 0 && sudo pmset -a sleep 10
```

Wake on LAN is on when the Mac is plugged in, so if you allow sleep again, another device
on the same network can wake it. It cannot turn on a Mac that is shut down, and some USB
Ethernet adapters do not support it. To turn it off, run `sudo pmset -c womp 0`; running the
script again turns it back on.

## Turbo Boost

Only some Intel Macs have Turbo Boost; on all others this step is skipped. Turning it off
makes the Mac cooler and quieter, but slower under heavy load. macOS has no setting for it,
so the script installs Turbo Boost Switcher, which comes with a kernel extension that does it.

The free app asks for your password at each login, so a startup task loads the kernel
extension instead, and reloads it after sleep. Leave "open at login" and "disable at launch"
off in the app; you only need it to turn Turbo Boost on or off by hand, which still asks for
your password.

Do not leave the app open: it then asks for your password each time the Mac wakes, such as
when you open the lid. The script closes it and stops it opening at login. Quitting from its
menu turns Turbo Boost back on until the next restart; to close it and keep Turbo Boost off,
run `pkill -x "Turbo Boost Switcher"`.

The first time, allow the kernel extension in System Settings > Privacy & Security (it may
be listed as "Legacy Developer") and restart. It is unsigned, and macOS accepts it only
because Apple keeps this exact build on an exception list, so a macOS update could stop it.

To keep Turbo Boost on, run this and restart. Running the setup script again turns it off again.

```sh
sudo rm -rf /Library/LaunchDaemons/com.newmac.turbo-boost-off.plist /Library/Extensions/DisableTurboBoost.kext
```

## Intel Macs

Homebrew's official installer no longer supports Intel, so the script installs
Homebrew from git into `/usr/local`. This needs Apple's Command Line Tools, which
the script installs first if they are missing. Homebrew plans to stop running on Intel in or after
September 2027.
