# Wallpaper Theming for Noctalia

![Wallpaper Theming: a butterfly photo, original on the left and recolored with the Noctalia theme on the right](wallpaper-theming/thumbnail.webp)

A [Noctalia](https://github.com/noctalia-dev/noctalia) plugin that automatically
recolors every wallpaper with the colors of your current theme. Pick wallpapers as usual:
it follows manual picks, rotation and theme changes. Your original files are never
modified.

Each color in the photo moves toward the closest colors of your theme, while light and
dark areas stay as they are.

See the [plugin's page](wallpaper-theming/README.md) for its settings and known limits.

## Install

You need Noctalia 5.8 or later and ImageMagick 7.

```sh
git clone https://github.com/VouDoo/noctalia-wallpaper-theming.git
cd noctalia-wallpaper-theming
noctalia msg plugins source add wallpaper-theming path "$PWD"
noctalia msg plugins enable voudoo/wallpaper-theming
```

Keep the folder: Noctalia runs the plugin from it. To update, run `git pull` there.

## Development

The commands above also set up a development copy: Noctalia reloads the plugin when its
files change. To check your changes (`tests/run.sh` needs the
[`luau`](https://github.com/luau-lang/luau/releases) command):

```sh
noctalia plugins lint wallpaper-theming
tests/run.sh
```

For editor autocomplete, fetch the API definitions:

```sh
curl -O https://raw.githubusercontent.com/noctalia-dev/official-plugins/main/noctalia.d.luau
```

The layout matches
[community-plugins](https://github.com/noctalia-dev/community-plugins), so the
`wallpaper-theming` folder can be copied there as is.

## License

[MIT](LICENSE)
