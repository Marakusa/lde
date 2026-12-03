# LDE - Liquid Glass, without the ass

Customized Liquid Glass shell, dock, and apps for KDE Plasma based Linux desktops.

<li><a href="https://github.com/Marakusa/liquid-glass-theme">Liquid Glass (Plasma Theme)</a></li>
<li><a href="https://github.com/Marakusa/liquid-dock">Liquid Dock</a></li>
<li><a href="https://github.com/Marakusa/scouter">Scouter (File Manager)</a></li>
<li><a href="https://github.com/Marakusa/liquid-settings">Liquid Settings (Settings Manager)</a></li>

Also installs [KDE Rounded Corners](https://github.com/matinlotfali/KDE-Rounded-Corners) by Matin Lotfaliei, a KWin effect that rounds the corners of your windows.

## Install

### What you need

- **KDE Plasma 6 on Wayland.** The dock, its glass effect and the rounded corners live in KWin,
  and the script builds them for Wayland, so they don't work on X11. Pick "Plasma (Wayland)" at the login screen. Liquid Shell is built and tested against
  KWin 6.8 and Qt 6.12; older versions may not build.
- **A distribution with recent KDE packages.** The script installs build dependencies on Arch
  (and CachyOS, EndeavourOS, Manjaro), Fedora and openSUSE Tumbleweed. Elsewhere it lists what
  to install and you do that yourself.
- **sudo**, to install packages and the apps into `/usr`. Don't run the script as root.

### With the script

```sh
curl -fsSL https://marakusa.github.io/lde/install.sh | bash
```

To pass options when piping, put them after `bash -s --`:

```sh
curl -fsSL https://marakusa.github.io/lde/install.sh | bash -s -- --skip theme
```

If you'd rather read the script before running it, download it first, or clone this repo:

```sh
curl -fsSL https://marakusa.github.io/lde/install.sh -o install.sh
less install.sh
bash install.sh
```

```sh
git clone https://github.com/Marakusa/lde.git
cd lde
bash install.sh
```

The commands below use `bash install.sh`; with the one-liner, use
`curl -fsSL https://marakusa.github.io/lde/install.sh | bash -s -- <options>` instead.

The script:

1. checks that this is Plasma 6 (and warns if the session isn't Wayland);
2. installs the build dependencies with `pacman`, `dnf` or `zypper`, after asking;
3. clones each repo into `~/.local/share/liquidde/src/` (or pulls the latest changes if it's
   already there);
4. builds and installs **Liquid Shell** (dock, top bar and the `liquidglass` KWin effect), loads
   the effect into the running KWin, starts the dock and offers to start it at login;
5. builds and installs **KDE Rounded Corners** and turns it on in the running KWin (its settings
   are in System Settings → Window Management → Desktop Effects → Rounded Corners);
6. builds and installs **Scouter** and **Liquid Settings**;
7. runs the **Liquid Glass** theme's own installer, which installs Kvantum and the WhiteSur
   GTK theme, icons and cursors if they're missing, backs up your current settings to
   `~/.config/liquid-glass-backup/`, and applies the theme. It asks before replacing your panels.

Build output goes to `build.log` in each repo's folder; if a build fails, the script shows the
end of it.

| Option | |
|---|---|
| `-y`, `--yes` | No questions: install dependencies, start the dock at login, apply the theme |
| `--no-deps` | Don't install build dependencies with the package manager |
| `--only dock,theme` | Only these parts (`dock`, `corners`, `scouter`, `settings`, `theme`) |
| `--skip theme` | Everything except these parts |
| `--src DIR` | Keep the sources somewhere else |
| `--uninstall` | Remove the selected parts again |
| `-- …` | Pass the rest to the theme installer, e.g. `bash install.sh -- --layout --tweaks` |

The theme installer's own options are `--layout` (replace your panels with the Liquid Shell
top bar), `--tweaks` (blur, Magic Lamp, Rounded Corners settings that match the theme, faster animations) and `--no-apply`
(copy the files only). See the [theme's README](https://github.com/Marakusa/liquid-glass-theme#install).

### After installing

- **Top bar:** if you didn't let the theme set up your panels, restart Plasma with
  `systemctl --user restart plasma-plasmashell`, then right-click the desktop →
  **Add Panel → Liquid Shell Top Bar**, and remove your old top panel.
- Log out and back in once, and restart open apps so they pick up the Kvantum and GTK styles.
- **After every KWin update, rebuild the KWin effects.** KWin won't load an effect built for
  another version, so the dock loses its glass and windows get square corners again:

  ```sh
  bash install.sh --only dock,corners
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

# KDE Rounded Corners (build dependencies: see its README)
git clone https://github.com/matinlotfali/KDE-Rounded-Corners.git
cmake -S KDE-Rounded-Corners -B KDE-Rounded-Corners/build -DCMAKE_INSTALL_PREFIX=/usr
cmake --build KDE-Rounded-Corners/build
sudo cmake --install KDE-Rounded-Corners/build
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect kwin4_effect_shapecorners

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

This removes the files the apps and effects installed (from each build's `install_manifest.txt`),
the dock's autostart entry and the theme files. Your settings from before the theme are in
`~/.config/liquid-glass-backup/`, and the sources stay in `~/.local/share/liquidde/src/`. If
you added the Liquid Shell Top Bar, remove that panel yourself (right-click it → Remove Panel).
