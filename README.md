# newmac

Sets up a new MacBook. Open Terminal and run:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mdvtkr/newmac/main/install.sh)"
```

Do not prefix it with `sudo`; it asks for your password itself.

It will:

1. Install Homebrew if missing, then run `brew update` and `brew upgrade`
2. Install Google Chrome, Karabiner-Elements, BetterDisplay and AlDente
3. Open the apps that need permissions, so you can approve them
4. Open the FileZilla download page (FileZilla is not in Homebrew)

Apps already in `/Applications` are skipped, so it is safe to run again.

To add an app, add a `"cask|App Name"` line to `APPS` in `install.sh`.
