"""The parts of the object QML talks to (app.AioLaunch), one area each, as mixins.

app.py keeps the core: the library, stores, games, launching and settings. Each part here adds
its slots, signals and properties to AioLaunch (PySide registers a mixin's like the class's own):

    accounts  store accounts: Blizzard, Humble, Steam on the web, sign-ins kept fresh, Xbox
    dlc       DLC: what each copy has, what is new, installing it
    installs  overnight installs, Cornerplay's updates, the tray, storage, the Install window, copying from other PCs
    modding   mods (Thunderstore, Nexus Mods), the Steam Workshop
    people    profiles and sync, family limits, favourites, collections, smart lists, stats, friends
    remote    the phone remote and game night
    running   how games run: the Proton A/B test, will it run here, what changed, logs, compression
    shop      deals: Epic's free games, Humble's shop, Steam bundles, wishlist sales, giveaways
    shots     screenshots
    system    this PC: the health check, launch problems, known fixes, prefix tools, backups, clean-ups
    tv        the couch: streaming, Play on TV, TV mode's quick controls and power menu, the in-game panel

A part cannot see another's class body: a signal that several of them name in a Property's
notify lives in signals.SharedSignals. Helpers they all use are in appcore.py.
"""
