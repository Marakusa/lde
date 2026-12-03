# LDE - Liquid Glass, without the ass

Customized Liquid Glass shell, dock, and apps for KDE Plasma based Linux desktops.

<li><a href="https://github.com/Marakusa/liquid-glass-theme">Liquid Glass (Plasma Theme)</a></li>
<li><a href="https://github.com/Marakusa/liquid-dock">Liquid Dock</a></li>
<li><a href="https://github.com/Marakusa/scouter">Scouter (File Manager)</a></li>
<li><a href="https://github.com/Marakusa/liquid-settings">Liquid Settings (Settings Manager)</a></li>

## Install

### What you need

- **KDE Plasma 6 on Wayland.** The dock and its glass effect live in KWin, so they don't work on
  X11. Pick "Plasma (Wayland)" at the login screen. Liquid Shell is built and tested against
  KWin 6.8 and Qt 6.12; older versions may not build.
- **A distribution with recent KDE packages.** The script installs build dependencies on Arch
  (and CachyOS, EndeavourOS, Manjaro), Fedora and openSUSE Tumbleweed. Elsewhere it lists what
  to install and you do that yourself.
- **sudo**, to install packages and the apps into `/usr`. Don't run the script as root.

### With the script

```sh
git clone https://github.com/Marakusa/lde.git
cd lde
bash install.sh
```

Or without cloning (read [`install.sh`](install.sh) first if you don't know where it's been):

```sh
curl -fsSL https://raw.githubusercontent.com/Marakusa/lde/main/install.sh -o install.sh
bash install.sh
```

The script:

1. checks that this is Plasma 6 (and warns if the session isn't Wayland);
2. installs the build dependencies with `pacman`, `dnf` or `zypper`, after asking;
3. clones each repo into `~/.local/share/liquidde/src/` (or pulls the latest changes if it's
   already there);
4. builds and installs **Liquid Shell** (dock, top bar and the `liquidglass` KWin effect), loads
   the effect into the running KWin, starts the dock and offers to start it at login;
5. builds and installs **Scouter** and **Liquid Settings**;
6. runs the **Liquid Glass** theme's own installer, which installs Kvantum and the WhiteSur
   GTK theme, icons and cursors if they're missing, backs up your current settings to
   `~/.config/liquid-glass-backup/`, and applies the theme. It asks before replacing your panels.

Build output goes to `build.log` in each repo's folder; if a build fails, the script shows the
end of it.

| Option | |
|---|---|
| `-y`, `--yes` | No questions: install dependencies, start the dock at login, apply the theme |
| `--no-deps` | Don't install build dependencies with the package manager |
| `--only dock,theme` | Only these parts (`dock`, `scouter`, `settings`, `theme`) |
| `--skip theme` | Everything except these parts |
| `--src DIR` | Keep the sources somewhere else |
| `--uninstall` | Remove the selected parts again |
| `-- …` | Pass the rest to the theme installer, e.g. `bash install.sh -- --layout --tweaks` |

The theme installer's own options are `--layout` (replace your panels with the Liquid Shell
top bar), `--tweaks` (blur, Magic Lamp, rounded corners, faster animations) and `--no-apply`
(copy the files only). See the [theme's README](https://github.com/Marakusa/liquid-glass-theme#install).

### After installing

- **Top bar:** if you didn't let the theme set up your panels, restart Plasma with
  `systemctl --user restart plasma-plasmashell`, then right-click the desktop →
  **Add Panel → Liquid Shell Top Bar**, and remove your old top panel.
- Log out and back in once, and restart open apps so they pick up the Kvantum and GTK styles.
- **After every KWin update, rebuild the glass effect.** KWin won't load an effect built for
  another version, and the dock then has no glass:

  ```sh
  bash install.sh --only dock
  ```

- To update everything, run `bash install.sh` again.

### By hand

Each repo can be installed on its own. The build dependencies are listed in each README.

```sh
# Liquid Shell: dock, top bar and glass effect
git clone https://github.com/Marakusa/liquid-dock.git && cd liquid-dock
cmake -B build -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build build
sudo cmake --install build
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect liquidglass
liquid-dock &
cp /usr/share/applications/org.kde.liquiddock.desktop ~/.config/autostart/   # start at login
cd ..

# Scouter (file manager) and Liquid Settings
for repo in scouter liquid-settings; do
    git clone "https://github.com/Marakusa/$repo.git"
    cmake -S "$repo" -B "$repo/build" -G Ninja -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_TESTING=OFF
    cmake --build "$repo/build"
    sudo cmake --install "$repo/build"
done

# Liquid Glass theme
git clone https://github.com/Marakusa/liquid-glass-theme.git
cd liquid-glass-theme && ./install.sh
```

### Uninstall

```sh
bash install.sh --uninstall
```

This removes the files the apps installed (from each build's `install_manifest.txt`), the dock's
autostart entry and the theme files. Your settings from before the theme are in
`~/.config/liquid-glass-backup/`, and the sources stay in `~/.local/share/liquidde/src/`. If
you added the Liquid Shell Top Bar, remove that panel yourself (right-click it → Remove Panel).
