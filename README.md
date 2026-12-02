# Epic Damage Meter (EpicDamageMeter)

A damage meter for World of Warcraft with real-time graphs and a custom UI.

Supported clients: Retail (Midnight), Classic Era, The Burning Crusade, Wrath,
Mists of Pandaria and WoW Forever.

## Download

- **Wago Addons:** [Epic Damage Meter on Wago Addons](https://addons.wago.io/addons/epic-damage-meter), also through the Wago app
- **GitHub:** the zip attached to each release on the [Releases page](https://github.com/JugoBetrugoTV/EpicDamageMeter/releases)
- **WowUp:** through the WowUp Hub, which reads the GitHub releases

Install by extracting the `EpicDamageMeter` folder into
`World of Warcraft/<client>/Interface/AddOns/`.

## Changelog

See [CHANGELOG.txt](CHANGELOG.txt). The in-game changelog is under `/edm config`.

## Releasing

1. Set the new version in every TOC file and in `C.VERSION` (`bump_version.py`).
2. Add the entry to `CHANGELOG.txt` and to the in-game changelog in `UI/Config.lua`.
3. Commit, then push a tag with exactly that version, for example `2.63.6`.

The GitHub Action in `.github/workflows/release.yml` then builds the zip, uploads it
to Wago Addons and creates the GitHub release. It needs the repository secret
`WAGO_API_TOKEN` (a Wago Addons API token). A tag containing `alpha` or `beta` is
released as alpha or beta.

Screenshots for the WowUp Hub go into a `.previews` folder on the tagged branch;
the Hub takes whatever is there when it processes a release. The folder is not
shipped (see `.pkgmeta`). Categories there come from the repository topics.
