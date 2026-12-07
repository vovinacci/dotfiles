# Sway Cheat Sheet

`Super` is the mod key. `Super+/` shows this list live, searchable, and runs the
binding you pick; it reads the `#:` description above each `bindsym` in
`home/dot_config/sway/config`, which is also where this page comes from. When a
binding changes, change its `#:` line and this page.

## Session and Apps

| Key             | Action                                              |
|-----------------|-----------------------------------------------------|
| `Super+Return`  | terminal (Ghostty)                                  |
| `Super+Space`   | app launcher                                        |
| `Super+/`       | key help                                            |
| `Super+Shift+e` | power menu: lock, log out, sleep, reboot, power off |
| `Super+Ctrl+l`  | lock screen                                         |
| `Super+Shift+c` | reload sway config                                  |
| `Super+Shift+v` | clipboard history                                   |
| `Super+n`       | notification centre                                 |
| `Super+Shift+n` | do not disturb                                      |
| `Super+Shift+m` | desk monitor to the other host (`monitor-input`)    |

## Windows

| Key                   | Action                                   |
|-----------------------|------------------------------------------|
| `Super+h/j/k/l`       | focus left / down / up / right           |
| `Super+Shift+h/j/k/l` | move window left / down / up / right     |
| `Alt+Tab`             | next window on this workspace            |
| `Alt+Shift+Tab`       | previous window on this workspace        |
| `Super+q`             | close window                             |
| `Super+f`             | fullscreen                               |
| `Super+Shift+f`       | float or tile window                     |
| `Super+Shift+Space`   | focus between tiled and floating windows |

## Workspaces

| Key                 | Action                                 |
|---------------------|----------------------------------------|
| `Super+1`..`9`, `0` | go to workspace 1-9, 10                |
| `Super+Shift+1`..`0`| move window to workspace 1-9, 10       |

## Window Mode: `Super+w`, then one key

The mode's name in waybar is its own key map. Every key returns to normal mode.

| Key              | Action                         |
|------------------|--------------------------------|
| `h` `l` `k` `j`  | snap: left / right / top / bottom half |
| `y` `u` `b` `n`  | snap: top-left / top-right / bottom-left / bottom-right quarter |
| `1` `2` `3`      | snap: left / centre / right third |
| `Shift+1` `Shift+3` | snap: left / right two-thirds |
| `f`, `Return`    | snap: maximise                 |
| `c`              | snap: centre                   |
| `r`, `BackSpace` | snap: restore                  |
| `t`              | layout: tabbed                 |
| `s`              | layout: stacking               |
| `e`              | layout: toggle split direction |
| `Esc`            | leave window mode              |

## Resize Mode: `Super+r`

| Key                 | Action          |
|---------------------|-----------------|
| `h` / `Left`        | narrower        |
| `l` / `Right`       | wider           |
| `k` / `Up`          | shorter         |
| `j` / `Down`        | taller          |
| `Esc`, `Return`     | leave resize mode |

## Scratchpad

| Key                 | Action                  |
|---------------------|-------------------------|
| `Super+-`           | show or cycle           |
| `Super+Shift+-`     | send window there       |
| `Super+Ctrl+-`      | pick a window           |

## Screenshots, Recording, Sharing

| Key             | Action                                          |
|-----------------|-------------------------------------------------|
| `Super+p`       | screenshot region: annotate, save or copy (satty) |
| `Super+Shift+p` | screenshot region to clipboard                  |
| `Super+Ctrl+p`  | screenshot region to `~/Pictures`               |
| `Super+Shift+r` | screen recording: start or stop (region, `~/Videos`) |
| `Super+Shift+s` | stop all screen sharing                         |
| `Super+Ctrl+s`  | screen-share scale: toggle 2x                   |

## Media Keys

Work on the lock screen too.

| Key                        | Action                 |
|----------------------------|------------------------|
| volume up / down / mute    | volume, mute audio     |
| mic mute                   | mute microphone        |
| play / next / previous     | media control          |
| brightness up / down       | monitor brightness (DDC) |
