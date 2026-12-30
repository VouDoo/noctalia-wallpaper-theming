# Wallpaper Theming

Automatically recolor every wallpaper with the colors of your current theme. Useful
with a fixed palette such as Everforest, Gruvbox or Nord, when the photos you like
clash with it.

## Plugin

| Field | Value |
| --- | --- |
| ID | `voudoo/wallpaper-theming` |
| Entries | Service: `service` |

## Requirements

- `magick`: ImageMagick 7, which creates the recolored copies.

## Usage

Enable the plugin in Settings → Plugins, then choose wallpapers as usual. The
`service` recolors whatever is shown: a wallpaper you pick, the next one in a
rotation, or the current one after a theme change. The previous wallpaper stays
on screen until its recolored copy is ready, usually two or three seconds the first time.

To adjust the look, open the plugin's settings and watch the desktop change:

```sh
noctalia msg settings-open-plugin voudoo/wallpaper-theming
```

Disabling the plugin brings the original wallpapers back.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `saturation` | `int` | `100` | How vivid the colors are, in percent. 0 is black and white. |

## Notes

- Your original wallpapers are never modified.
- Each color moves toward the closest colors of the theme: its accents, error, background
  and text colors. Light and dark areas stay as they are.
- The plugin never deletes a file. Recolored copies are JPEG files saved in the
  plugin's data directory, as `recolored/<monitor>/1/<name>.jpg` and
  `recolored/<monitor>/2/<name>.jpg`. Changing the theme or the settings overwrites
  the copy that is not on screen, so there are at most two per wallpaper and
  monitor. A small `.source` text file next to each records its original, and
  `recolored/<monitor>/colors.ppm` holds the last color table.
- If Noctalia closes while a wallpaper is being recolored, or reloads the plugin then and
  the file name contains several spaces in a row, the previous wallpaper stays. Pick the
  new one again.
- Disabling the plugin leaves the recolored copy in place in two cases: when the
  original's file name contains several spaces in a row, and on a monitor that is
  unplugged at that moment. Pick a wallpaper there to replace it.
- To empty the `recolored/` folder, first disable the plugin and check that every
  monitor shows an original wallpaper.
- When the theme is generated from the wallpaper, the two already match, so
  nothing is recolored.
- Noctalia does not tell plugins when the wallpaper changes, so the original may
  show for an instant: when it loads faster than the plugin reacts (within about
  50 ms), the start of its transition plays, then reverses. When the plugin
  starts on an original wallpaper, that one is shown until its copy is ready.
- While nothing changes, the plugin compares a few values in memory 20 times a
  second and reads no file. An image edited in place is recolored again the next time it is
  picked, or when the theme or settings change.
- Theme presets saved with a favorite wallpaper do not work: Noctalia matches them by
  path, and the recolored copy has another one. The preset shows briefly, then the
  previous theme returns.
- A JPEG larger than the screen is loaded at a reduced size, never below the screen's,
  to save time and memory. This does not apply to the `center`, `repeat` and `span` fill
  modes. Changing the resolution or the fill mode can make a new copy.
- Transparent images get a black background instead of Noctalia's fill color.
- GIF files are left alone. Video wallpapers drawn by other programs or plugins
  are not recolored.
- Noctalia finds the next wallpaper from the one on screen, which is a copy. So
  `wallpaper-next` and `wallpaper-previous` with a monitor name, and alphabetical
  rotation with one folder per monitor, always go to the first image. Without a
  monitor name, and with random rotation, they work.
- The processes started are `magick`, and `noctalia msg wallpaper-set` to bring the
  originals back when the plugin is disabled, or to keep a new pick when it is
  reloaded. There is no network access.
