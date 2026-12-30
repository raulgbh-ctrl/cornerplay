# Changelog

What changed in each Cornerplay release, newest first. Add to **Unreleased** as you go;
`tools/release.sh X.Y.Z` turns it into the release's notes. Older releases: see GitHub releases.

## Unreleased

## 0.39.0 (2026-12-30)

**Added**
- **Epic play time**: the hours Epic counted for your account, on any PC, are added to the ones you play through Cornerplay.
- **Steam updates**: an installed Steam game with an update waiting has the "Update ready" mark and an Update button. Play never asks about it, as Steam updates its games itself before they start.
- **Repair files** for Steam games, in a game's Options and in TV mode: Steam checks the files and fetches the broken ones.
- **GTA V from Epic** (and GTA V Enhanced) on Linux: Rockstar's launcher wants Epic's launcher to have started the game, so a small stand-in, downloaded the first time you play it, does that. GTA Online stays closed to Linux: Rockstar's anti-cheat does not allow it.

**Changed**
- **Games open from their own art**: a game's page begins with its picture, still unlit, and the opening lights it, instead of a drawn wall in front of it. The name comes first, then Play.
- **Cleaner Play buttons**: eight well-drawn shapes instead of over sixty, in the game's own colour and lettering. While a game installs or updates, its button fills up and says how far it is.
- **Starting a game** shows its logo filling with light.
- **Settings fold**: each tab is a short list of groups that open when you need them, and searching opens the ones that match.
- **Errors in plain words**: what could not be reached and what to do about it, instead of a technical name.
- **TV mode**: a clock you can read on any picture, and the line beside Play in two short lines, on the desktop too.
- **Proton's own fixes for your Epic, GOG, Amazon and Humble games**: GE-Proton and UMU-Proton carry fixes for many games (Borderlands 3, GTA V, BioShock), and now recognise them outside Steam too.
- **A newer Epic tool**: legendary 0.21, from its own project again. It handles the newer ways Epic packs its games. After a Cornerplay update, the store tools it downloaded go to their newest release by themselves.
- **Battle.net names new games by itself**: titles and launch codes come from the Battle.net app's own list, so games added to Battle.net later show and start properly. Overwatch has its present name.

**Fixed**
- **Signing in to Steam works again**: Steam removed a page Cornerplay needed, so the sign-in window never closed and a good sign-in was called expired.
- **A run-out Blizzard link can be renewed**: Accounts offers "Link account" again instead of only "Unlink account", and the sign-in window closes when it is done.
- **Missing Steam games**: Steam leaves games it has not reviewed yet out of its answer unless asked for them, so some you own were not in the library.
- **Smoother game pages**: the first time a game's page opened, it stumbled as the picture grew. The name and the Play button are now drawn once and scaled on the way.
- **Installing from Battle.net while it is kept ready in the background**: its window stayed hidden, so Install seemed to do nothing. It now comes forward.
- **Typing with a controller in TV mode**: the arrows did not move over the on-screen keyboard. On its symbols page, Delete also stuck out over the edge.
- **Settings, notes and play time survive a power cut**: Cornerplay keeps the copy from before the last change and reads it when a file is damaged. Before, it started from nothing and saved that over them.
- **Streaming with Moonshine**: after a Steam game, Steam's window no longer covers Cornerplay, and Cornerplay's own checks no longer bring up the keyring's password question.
- A game's page no longer waits for a sleeping disk to list the Proton versions.
- **A rare crash when Cornerplay started slowly**, mostly the first time on Windows: the part that notes down why the window does not answer could read memory that was just freed.
- Install on Overwatch and Diablo III did not open their pages in the Battle.net app.
- World of Warcraft Classic Era and the anniversary version asked Battle.net for the current Classic instead of themselves.

## 0.38.0 (2026-12-27)

**Added**
- **Covers tilt again**: in the library, the cover you point at tips toward the mouse, like a game case held in the hand, over a soft glow in the game's own colour, and gives a little when you click.
- **Metacritic score** on a game's first screen, beside your play time, and on its page in TV mode, for games Steam lists a score for.
- **Stop trying fixes**: while Fix it for me works through its fixes, the game's page says which one it is on and has a button to stop, on the desktop and in TV mode. The game's settings go back to how they were.

**Changed**
- **No more light under the mouse**: the glow that followed the pointer, the glint it left on the edges of covers and panels, and the banner that leaned after it are gone.
- **Calmer covers**: only the cover rises when you point at it, its title stays in line; the page behind no longer changes colour with it.
- **The details card** beside a cover fades in and out, stands clear of the cover and no longer repeats what the cover's labels say.
- **Tooltips** have the app's own look, and open beside the narrow side bar instead of over its icons.
- **Stats** have one main chart, the last two weeks; today, this week and the busiest month stand out in colour.
- **A game's page** lines up with its first screen: the details and pictures start under the logo and Play, and use the window's width.
- **The store page** shows prices in plain text instead of red, and only free games have a badge.
- **The same words everywhere**: "Update ready" and "Play", on the desktop and in TV mode.

**Fixed**
- **Missing trailers and pictures**: a game from Epic, GOG or Amazon whose Steam page was only found later stayed without its trailer, pictures and scores for up to a month. Games Steam no longer sells (Rocket League, Fall Guys, Death Stranding) have theirs too, and games only Epic sells get them from Epic's own store.
- **Booster Pack Heroes** opened with Palworld's animation. It now opens as the card game it is: the cards are dealt and turned over.
- **Saves from your other PC**: for a game that keeps its saves in its own folder they went to the folder that PC has it in, so the game here never saw them. They now go to the game's folder on this PC, also after a game was moved. Both PCs need this version.
- **Stats** counted "today" as the last 24 hours and "this week" as the last 7 days, so last night showed up under today and the week did not match its bar. Both go by the calendar now.
- Launch options with a quote left open held the game on its starting screen; it now says what is wrong at once.
- Two games started at the same moment could get each other's options (Proton version, frame cap).
- Steam's sale shelf could show the same game twice.

## 0.37.1 (2026-12-22)

**Changed**
- **Lighter library**: about 45 MB less memory with the library open, and 80 to 95 MB less after scrolling through a big one. The parts of a cover you rarely see are only made when they are needed.
- **Smoother search**: clearing the search in a big library held the window for a quarter of a second; now about 0.06 s.
- **Less work while scrolling**: about a third less processor time.

**Fixed**
- With no network, or a cover whose link is dead, the library kept redrawing for as long as it was open (a third of a processor core on a 320 Hz screen).
- Small labels on covers got coloured edges after a search.
- Opening a second game's page turned the banner black at once, before the page had grown over it.
- The cover that flies to a game's page and back was taller than the one on its card: it landed doubled.
- A game's logo could be missing from the banner after its page closed.
- Closing a page while it was still opening changed the banner under it and ended with a jump. It now fades, and the banner follows.
- With the library scrolled down, a closing page shrank a little and was then gone at once. It fades now.
- "Last played" popped in and out while a page grew or closed; the library shone through under its lower edge.

## 0.37.0 (2026-12-22)

**New: every game in its own world**
- **A game opens as what it is about**: Cornerplay reads its title, tags and description. A nuclear wasteland opens in a flash, Mexico behind cut paper, pirates on creaking planks, Vikings under northern lights, hell in flames. Minecraft is built out of blocks. 39 new worlds in all, from castles, wizards and starships to heists, zombies, mechs, gardens and Lovecraft; Palworld has its spheres and creatures. Hardly any game keeps a general look.
- **No two games open alike**: the way in leads through the game's own emblem, which arrives in one of seven ways, shines, and turns to glass; sparks, snow, petals, bubbles, stars or pixels fly out of it, and light rolls through the picture as the camera draws back. Then the picture stands still, and only its light follows your pointer. Behind it a page turns, a map unfolds, the mist lifts, an iris of iron opens, a wiper clears the rain, a flare falls. Games of one world take different ways, from different sides, with their own doors and gates, at the game's own pace.
- **An emblem for every game**: a pickaxe for Minecraft, a knight's helmet for Kingdom Come. It opens the banner, sits on the Play button (three more things that belong to the game look over its edge when you point at it) and fills up while the game starts. New games get theirs from their title, tags and description, and keep it.
- **Choose it yourself**: a game's Options > Look picks another world or another emblem.
- **The game's name arrives in its own way**: burnt in, frozen, painted, chalked, dealt like cards, blown together from sand.
- **Play and Install are made for the game**: dozens of clean shapes in metal, wood, ice, stone, paper or plastic. They are still until you point at them: then a light runs over them, they glow, and flash when pressed. In TV mode too.

**Changed**
- **The pictures stand still**: no more weather, drifting things or moving scenery behind the banner, a game's page and TV mode. All of it now goes into the moment a game opens.
- **Smoother all round**: a game's page waits for its picture, then grows in one movement that starts at once and lands softly. The banner's own game grows straight out of the banner. The cover you click is the one that flies to the page and back, not a copy of it.
- **TV mode**: a game's logo, line and Play button come in together, with no plain title first and no button changing shape. Its picture is loaded once instead of twice.
- **Titles stay off the faces**: Cornerplay looks for the calmest place in each picture, left or right, higher or lower, and puts the game's name there. A name no longer stands behind a character that hides its letters.
- **Games without a logo have a proper title**: set in a typeface that goes with the game, as big as fits, with its Play button to match.
- **Better pictures for old games**: a washed-out banner gets its contrast back, and a blurred one gives way to a screenshot of the game.
- **A calmer top bar**: Filters, View, Add and Refresh are quiet icons; their names show when you point at them.
- Dialogs: the room behind dims softly. The bars in your statistics rise from the ground.
- **Reduce motion** now also stops the flying cover, sliding dialogs, the launch card and a few small movements it had missed.
- **The first banner is there sooner**: each world is a small effect of its own instead of one that held them all.

**Fixed**
- **Every game's title can be read in its banner**: logos made of black or dark letters (Half-Life 2, Civilization VI, The Walking Dead) are lit up in their own colours, and logos that come as a small drawing in a large empty picture (most of GOG's) are shown at full size. On a game's page and in TV mode too.
- **Epic and GOG games get their logos**: games these stores sell under a longer name than Steam ("Dishonored - Definitive Edition") are found now, and with a SteamGridDB key their logos come from there when Steam has none (WRC Generations, Fall Guys, Fortnite). Art that was not found is looked for again after two weeks.
- **Brotato's name is no longer half hidden behind him**: whether a character would hide the title is measured just as it is drawn.
- The banner no longer says Install for an installed game when the game opened last is a hidden one.

## 0.36.0 (2026-12-22)

**New: one look, built around the games**
- **The whole app is redrawn**: a dark, quiet room where the games' own art does the talking. The banner, a game's page, the launch and TV mode are staged from each game's picture, dressed as the kind of game it is, with depth and one light that follows the pointer. Store, Settings, downloads, stats and every dialog follow.
- **A game's page fills the window**: it grows out of the banner. Scroll for what the game is, everything known about it in one list, its trailer, its pictures and the rest. A bar with the sections and Play stays at the top.
- **The same design without a graphics card**: the pictures as they are, no moving light.
- **Every game is staged as the place it happens in**: snow falls and ice creeps over a frozen world, light ripples and bubbles rise under the sea, sand blows, blossom drifts past a red sun, wheels turn in a city of steam, a lantern lights a cave, the moon falls through the window of an old house, searchlights cross the smoke of a war, ash and embers follow the end of the world, leaves fall in a forest, rain runs down a window in the city. Each opens in its own way. A game without a clear place is dressed as the kind of game it is. Horror takes the light away in any of them, and brings the picture a step closer each time. Pixel art has weather in pixels. Everything rests when you do.
- **A game's page wears the game's look to the end**: its colours, the lettering of its logo, its picture faintly behind the details.
- **Play closes the page the way it opened**: ice melts away, the door shuts, the water drains, and the game comes up on what is left. The launch screen now also shows when you press Play on a game's page; it was hidden behind it.
- **Hear the place** (Settings > TV & sound, off by default): every game's page has a quiet sound: wind over snow, a deep sea, a forest, a clock in an empty house, a race track in the evening. It fades out when the game starts, and your background sound makes room for it.
- Choosing another background sound plays it at once.
- **A new icon**: light spreading from the corner, and play standing in it. In the app it takes your accent colour, and it spreads when Cornerplay starts.
- **Black logos** are readable on the dark stage.
- **Play looks like the game's own title**: Cornerplay reads each game's logo (its letters, how heavy they are, whether they lean, its colour) and sets the Play button and the line beside it to match, in one of 15 typefaces and nine shapes: a carved plate for Elden Ring, a yellow slab that leans for Cyberpunk, blackletter for Castlevania, stepped blocks for Undertale. In TV mode too.
- **Minecraft gets its title, banner, pictures and description** (Prism Launcher instances); a modpack's own name stands beside Play.

**Changed**
- This look replaces the older ones: theme packs, skins, light themes, the other Home layouts, backgrounds, the greeting and the Continue playing row are gone. Your accent colour stays, or follows your wallpaper; so do cover size, the views, a collection's own picture, the sidebar's order and every accessibility option.
- **Tidier**: the toolbar, the filters, the banner and the covers end on one line; the side bar's buttons are evenly spaced, and a small window no longer cuts one in half; Settings' rows line up with their headings; the filters are plain words.
- **A shorter side bar**: every store, shelf and list is behind one button, which shows the one you are looking at. Pin the ones you use most and they get a button of their own. Accounts moved into Tools. With the names shown, the side bar is as it was.
- **Quieter covers**: a line stands under a cover only when it says something (hours played, an update, a download).

**Fixed**
- **A game's page opens without a hitch**: the installed Proton versions are remembered instead of looked for on the disk every time.
- **Escape closes the small menus** (Tools, View, More, right-click): it did nothing.
- **The banner keeps its game and its picture**: it changed when the pointer rested on a cover, and again when better art was found in the background. It now shows the game you last opened or played, and a game's page starts from the same picture.
- **Another game picked while a page is open** ("More like this", Ctrl+K) showed the page of the new game with the description and facts of the old one, and a note being typed ended up with the wrong game.
- **Epic games showed their title twice**: Epic's wide art has it printed on. Banners without a title go first now.
- **A slow picture** left the game before in its place, with the new game's cover on top. It fades after a moment, and Play no longer waits for the picture.
- **A hidden game leaves the banner**, and so does another person's game when you switch person.
- **TV mode opened from a game's page** came up behind that page.

## 0.35.6 (2026-12-19)

**Fixed**
- **The right-click menu fits the window**: on a cover near the bottom, the menu ran past the window's edge and its last rows could not be reached. It now opens upward when there is no room below.
- **TV mode's quick menu shows every tab**: on a smaller screen the last tab (TV mode) was cut off at the edge.
- **A game's Proton log, before there is one**: it said "Nothing in this log looks wrong" for a log that does not exist yet. It now says the log is written the next time the game starts.

**Better**
- Short windows are short: What changed, Proton log and Downloads are as tall as what they show, not a big empty box.
- Small touches all over: Battle.net's line in Accounts is no longer cut short, the TV screen choice in Settings shows in full, "Custom Proton folder" says what it does, an empty Shelves heading no longer shows in the sidebar, the numbers in TV mode's yearly stats line up, the look preview greets you by the time of day, and Options has its icon like every other window.

## 0.35.5 (2026-12-16)

**Fixed**
- **Art for newer Steam games comes in straight away**: Steam moved the pictures of games from 2025 on to new addresses, so their banners and headers only appeared after a few failed tries. Cornerplay now asks Steam for the right address first, and on a large screen more games get their sharp double-size banner (Hollow Knight among them).
- **Cornerplay in Romanian is Romanian again everywhere**: about 130 bits of text added in recent versions (the update question before playing, the library's refresh button, TV mode's game options, several messages) showed in English. All are translated.

**Better**
- Tidier insides: the main window and two of the largest parts of the app are split into smaller files. Nothing changes in how Cornerplay works; it is easier to keep improving.

## 0.35.4 (2026-12-15)

**Fixed**
- **Steam is never closed under a running game**: changing Steam HDR, "Cornerplay's options in Steam", a game's Proton or Steam Input, or syncing your games into Steam closes Steam for a moment. With a Steam game running it now says so and waits for you, instead of closing the game with it.
- **DLC you own show as owned on Epic**: the store and your library name some DLC differently ("AWE: Expansion 2" and "Control Expansion 2 AWE"); they are now matched. A season pass shows as owned when you own everything in it.
- **DLC you just bought show without a restart**: coming back to Cornerplay looks at Epic and GOG again (at most every 10 minutes), and an open DLC window updates by itself. Refresh asks GOG and Steam again which DLC you own.
- **TV mode goes back to full screen after a game**: on Hyprland a game's window took full screen from TV mode, which then stayed a small window.

## 0.35.3 (2026-12-15)

**Fixed**
- **Update works for a copy run from git**: the banner's Update button did nothing there. It now pulls the new version, even with edits of your own in the folder; only when the new version changes the same files does it stop, and it says which files.

## 0.35.2 (2026-12-14)

**Fixed**
- The Windows installer for 0.35.1 did not build, so 0.35.1 was never published: everything below comes with this release.

## 0.35.1 (2026-12-14)

**Faster**
- **Settings respond at once**: changing a setting used to re-run everything on screen that shows any setting (about 45 ms, a visible hitch on a fast screen); now only what shows that one setting updates.
- **Smoother library refreshes**: each store reporting back costs about a third of what it did, and Cornerplay no longer runs a system tool five times per refresh to check Xbox's libraries.

**Fixed**
- **Streams from an HDR screen look right**: with HDR's SDR boost on, the stream came out oversaturated on the other screen. The screen goes to plain colours while streaming and back to HDR after.
- TV mode's Library shows covers in their real shape; they were stretched, cutting the sides off the games' logos.
- A downloading game's title no longer sits under its "Installing" strip.
- TV mode's messages appear along the top instead of over the game in focus, and its menus no longer let the clock show through.
- A game page's scrollbar sits at the window's edge instead of over the game's art.
- The card you get by pointing at a cover no longer opens with an empty block where its art goes.
- The in-game panel's outline runs all the way round.
- "Closed right away" no longer says it twice, and an empty search no longer shows "0 games" too.
- A view setting from an older version shows your covers instead of an empty library.

## 0.35.0 (2026-12-14)

**New**
- **HDR while playing reaches the game too** (Linux, Hyprland): besides turning the screen to HDR, a Windows game now runs on Wine's own Wayland driver with Proton's HDR switched on, so its HDR option works (under XWayland it never saw an HDR screen). Turn Wayland off in the game's Options to keep it on XWayland; games under gamescope keep gamescope's own HDR option.
- **Cornerplay's options for Steam games** (Linux; a Steam game's Options > "Cornerplay's options in Steam"): Steam starts the game through Cornerplay, so its frame cap, MangoHud, FPS counter, GameMode, gamescope, fast cores, NTSYNC, Wayland, HDR, graphics card and sound output apply, and Cornerplay sees the session: performance recording, the performance coach, the after-session card and Do not disturb work for Steam games too. Cornerplay goes into the game's launch options in front of what you have there, and comes out again without touching the rest. If anything goes wrong on Cornerplay's side, the game still starts as Steam meant it to.
- **HDR while playing for Steam games**: turning it on for a Steam game puts the HDR switches in its launch options in Steam (Steam is closed for a moment meanwhile), in front of whatever you have there; turning it off takes out only what Cornerplay added.
- **Stream now, copy meanwhile**: streaming a game from another PC at home that can also share it (Settings > People & sync) copies it to this PC at the same time, so the next Play runs it here. While Moonlight streams, the copy keeps to 15 MB/s so the stream keeps the network; when the stream ends it goes at full speed.
- **Frame caps that fit your screen**: the frame cap lists, and the performance coach's suggestions, come from the screen in front. With VRR working, they stop just under the top of its range (291 fps on a 320 Hz screen, 138 on 144 Hz); without VRR they divide the refresh rate exactly (160, 80, 64 or 40 on 320 Hz), so frames stay evenly spaced.
- **Play asks when an update is waiting**: Play and Resume on a game with an update ready offer "Update first" or "Play now", instead of starting the old version without a word. TV mode asks too, in a sheet you answer with the controller.
- **The welcome line says what's new**: what's downloading and how far (click it for Downloads) and how many updates are ready; "You were in…" only when there's nothing new.
- **Continue playing tiles use their empty side**: the hours played, and a Play button while you point at one.
- **Downloads in the narrow sidebar**: what's downloading shows as its cover inside a ring that fills as it goes, with its percentage, a download arrow and a count when more wait; click it for Downloads.
- **A game's page scrolls with its art**: the picture drifts up as you scroll instead of staying put behind the text.
- **TV mode keeps the update marker on the game in focus**: its moving cover art used to hide it.
- **The refresh button is labelled** like the buttons beside it, and its tooltip says when the library last refreshed.
- **How it ran, on the game's page**: under the cover, the last recorded session's average frame rate and its lows.
- **The Slate look can show the sidebar's names**: the new button by Settings at the bottom of the sidebar (or Settings > Appearance) switches between icons only and icons with names.
- **The note sits beside the status and stars** on a game's page, so the description starts a row higher.

**Fixed**
- A Steam download that was going when Steam closed no longer sits in Downloads until Steam next starts.
- Cornerplay keeps its own font when a desktop theme (qt6ct, qt5ct, KDE) tries to put the desktop's font on it a moment after start.
- Several of a game's Options were not kept: HDR while playing, Wine Wayland, NTSYNC, DLL overrides, sound output, low audio latency, the graphics card, the screen mode and VRR, fast cores, pause when you switch away and Battle.net's direct start looked set and were gone the next time.
- Switching the screen to HDR for a game keeps how SDR looks in HDR (its brightness, saturation and white level) instead of resetting them.

## 0.34.0 (2026-12-10)

**New**
- **Achievements, one by one** (Steam, GOG, Epic and Xbox): click the count on a game's page, or Achievements on its page in TV mode, for the whole list: what you have and when, what is still to get and how far along, how rare each is, secret ones kept secret. Unlocked first, then the most common of those left.
- **Achievement pop-ups while you play** (Settings > Games & Proton > While you play): GOG, Epic and Xbox games tell you of each new achievement within a minute (Steam shows its own), and the after-session card lists the ones you got. Cornerplay's own Do not disturb lets them through.
- **Epic achievements**, from Epic's own service with your Epic sign-in: progress on the cover and the game's page, and the list.
- **GOG games unlock achievements without GOG Galaxy**: comet, the open-source stand-in Heroic uses, runs beside each GOG game (Linux), downloaded once and checked against its published checksums. Settings > Games & Proton can turn it off.
- **Steam achievements with just your Steam sign-in**: no Web API key needed when you are signed in to Steam in Accounts.
- **Stand-in controller** (Settings > Games > Controllers, on by default): a game Cornerplay starts gets a virtual Xbox 360 pad from the first moment, so Play starts it at once even when your wireless pad is asleep. When the pad wakes it steers the stand-in, a pad that sleeps mid-game comes back to it, and the game's rumble reaches your pad. Games are told to skip the real pad, so it is never counted twice. Steam's games keep Steam Input and the wait for a sleeping controller.
- **Installed tab in TV mode's Library**: All games, Installed, then each store, along the top; LB / RB moves between them.

**Fixed**
- A GOG game that only shows the achievements you have no longer claims you have them all.
- A Steam sign-in that ran out no longer shows "Steam Web API: Expecting value" on every refresh: Cornerplay renews the session when it can, and when a Web API key already lists your games it says nothing.
- **Humble Bundle works again** after Humble's November rebuild: your DRM-free games are listed and install from the new site (Steam, Epic and Battle.net keys still show up in those stores once redeemed).
- **Steam downloads show their real progress**, speed and time left: Steam writes its own figures only when a download starts, so Cornerplay now reads the files Steam is writing.
- **Battle.net downloads show their real progress**, speed and time left, from the Battle.net app itself, and a spinner while it finishes instead of falling back to 0%.
- **Play on a Battle.net game works while the Battle.net app is open**: it used to wait until you closed the app. The same goes for a game's Install page and its uninstaller.
- **Uninstall for Battle.net games** (game page, right-click menu, TV mode and Storage): it runs Blizzard's own uninstaller.
- **Save backups for Battle.net games on Linux**: their saves, in the Battle.net app's prefix, were never found.
- **Battle.net comes back from its tray icon during a game**: Cornerplay hides it only while the game starts.
- **Accounts says when your Steam sign-in has run out**: until you sign in again Steam Family's games are missing, and it used to still say they were all there.
- The Outer Worlds 2 on Battle.net has its proper name, Play code and box art.

## 0.33.0 (2026-12-07)

**New**
- **Fix it for me**: when a game closes right away, Cornerplay can try the fixes that suit the problem one at a time, starting the game after each: a missing runtime, then tweaks such as turning off fsync, then other Proton versions, then a repair. It keeps the one that gets the game running, remembers it for the next game with the same problem, and puts everything back if nothing works. In TV mode the problem shows as a menu for the controller.
- **Performance tips** on a game's page, from how it ran: a frame cap when it runs hot or the frame rate jumps around, a faster Proton you already tried, an A/B test when only one was used, and a look at your drive when it loads slowly. One press applies each.
- **Ratings and the trailer** on a game's page: Steam's user reviews, Metacritic and the Steam Deck rating, and Watch trailer, which plays it large and with sound.
- **Steam Input per game** (Options): on or off for one Steam game, the same as its Controller setting in Steam.
- **Wait for a sleeping controller**: Play holds the game for up to 15 seconds until a wireless pad that was asleep wakes, so the game sees it.
- **Styles** (Settings > Appearance): Calm, Rich and Showcase set every look option at once, with Undo, and a live preview of the library shows each change.
- **Mod load order and conflicts**: the Mods page says which mods replace each other's files (in Skyrim and Fallout 4 also the files inside their .bsa and .ba2 archives) and moves a mod earlier or later.
- **Plugin store** (Settings > Advanced > Plugins): install plugins other people wrote, checked against the store's list; they start switched off.
- **Phone library**: the web library is made for phones, with Home, Library and Downloads, a sheet for each game, and it can go on the home screen. A phone that typed the code once stays signed in after restarts.
- **Save history**: the last few backups, then one a day for a week and one a week for two months; pin one to keep it for good. Other PCs' latest saves in the sync folder can be restored from the same list.
- **Start in TV mode at boot** (Settings > TV & sound): straight into the Cornerplay (TV) session, without the login screen (SDDM and LightDM).

**Better**
- Settings are sorted into six tabs: Appearance, TV & sound, Games & Proton, People & sync, Library and Advanced.
- The TV session starts Cornerplay again after a crash (three times in a minute at most) instead of going back to the login screen, and keeps a log in ~/.local/state/cornerplay/session.log.
- Romanian: the new text is translated.

## 0.32.3 (2026-12-07)

**Better**
- The window opens quicker: a game's page, the store and mods are built the first time you open them instead of at start (a third fewer objects to make), and after an update the interface is compiled in the background while Cornerplay sits in the tray or a game runs, so opening it again takes a quarter of a second instead of a second and a half.

**Fixed**
- A controller that works in some games and not others: when Linux was updated and the PC not restarted, the controller's driver cannot load, so games outside Steam Input see no controller. Starting a game now says so once (restart to fix it), and the Health check has a Controller driver row.

## 0.32.2 (2026-12-07)

**Better**
- Romanian: every string is translated.
- Demo mode (`--demo`) runs in a throwaway home of its own, so it never reads or changes your settings, games, Steam or Proton prefixes, and it will not update Cornerplay, change system settings or import from another install.

**Fixed**
- The window could stop answering for good while covers loaded: the check for missing art ran on Qt's image thread and could lock up with the window. It now runs in the background after an image fails.
- Switching shelves or Installed could freeze the window for seconds in a big library: every cover and icon kept its own watch on the screen, and taking a shelf's covers down searched them all for each one. They now share one value.
## 0.32.1 (2026-12-07)

**New**
- **Leftover game folders** (Storage): when an uninstall cannot remove a game's folder because the game wrote its own saves or settings into it, Storage lists the folder with its size and how many save files it holds. Keep saves, delete zips the saves into your save backups first, then removes the rest. The message after such an uninstall now says what stayed behind instead of a plain "Removed".

**Better**
- Freezes leave a clearer trace in logs/threads.txt: short stutters are recorded too, also when a long call inside Qt holds everything up, and a freeze of 3 seconds or more adds Qt's own stack (needs elfutils' eu-stack), so it can be pinned down.
- Quitting no longer waits for long rounds of cover and ProtonDB lookups to finish in the background; what is left is looked up next time.
- When the Play together data arrives, only the lists that show it are sorted out again, not all four.

**Fixed**
- Humble Bundle said "signed in as Signed in".
- Quitting could wait on queued animated-cover lookups.
- The freeze log's file was left open when Cornerplay closed.

## 0.32.0 (2026-12-06)

Not released on its own: everything in it came out in 0.32.1, above.

## 0.31.2 (2026-12-03)

**Better**
- **Animated covers move on their own** (Settings > Appearance): every cover on screen with SteamGridDB animated art plays, not only the one you point at. Each game's art is made once into a small set of frames in the cache folder (at most 400 MB), and they all step together on one clock, only while they are on screen and the library is in view: a whole screen of them costs a few percent of one CPU core.

## 0.31.1 (2026-12-03)

**Better**
- Slate's accent follows your wallpaper with a quieter colour: on Ryoku it takes the palette's third colour instead of its pastel main one, so a reddish wallpaper no longer turns everything pink.
- Slate covers no longer have the coloured store strip along the bottom.

**Fixed**
- Animated covers never showed when the game also had a trailer: the trailer took over after a second, before the animated art had loaded. A cover with animated art now plays that, and the trailer is left for games without it.
- Settings > Appearance > Sidebar: the eye and the arrows saved nothing, so hiding or moving a store did not stick.
- A warning loop in the A to Z strip ("Binding loop detected") when the library changed.

## 0.31.0 (2026-12-03)

**New**
- **What's new**: after Cornerplay updates itself, it shows once what changed (from this file, now inside the app).
- **Animated covers** (Settings > Appearance): a cover you point at moves, when SteamGridDB has animated art for it. Needs your SteamGridDB key.
- **Undo the last update's settings** (Settings > Back up Cornerplay): your settings are backed up by themselves before every update (the last 5 are kept), and one click puts them back.

**Better**
- Slate: a game's page in Slate's sharper shapes (the back button, the section tabs, the facts, tags and cards, the note field), and a Slate start-up screen: the name in tracked capitals over a soft glow of your accent, with the accent line drawing itself out.

**Fixed**
- Animated covers and banners in TV mode never showed: SteamGridDB refused every request (it does not serve GIFs, which Cornerplay asked for too). Games are looked up again.

## 0.30.0 (2026-12-03)

**New**
- **Save look / Load look** (Settings > Appearance > Theme pack): your whole look in one file (theme, colours, corners, fonts, spacing, skins, the look switches, the sidebar's order), to keep or give to someone. Undo puts back how it was before a load.
- **A to Z down the side of a big library** (over 60 games, sorted by name): only the letters you have games for, the one you are at lit; a click scrolls there.
- **Slate: each game's own colour**, an option under Desktop skin: Home's banner and TV mode in the game's colours instead of your wallpaper's accent everywhere.
- **Health check > Start-up**: how long the window took to be ready, and what to do when it is slow.
- When the window stops answering for 10 seconds, what every part of Cornerplay was doing is written to `logs/threads.txt` (also any time with `kill -USR1`), so a freeze can be pinned down.

**Better**
- Slate: the Tools, Accounts and Settings buttons on coloured tiles like the rest of the sidebar, sharper corners on dialogs, and TV mode's shelf names in Slate's lettering.
- Theme pack tiles show a glimpse of each pack's layout: its corners, and Slate's icon rail.
- The sidebar's tooltips say "Steam · 42 games".
- Settings: type right away to find a setting, and Ctrl+F there goes to Settings' own search.

## 0.29.0 (2026-12-03)

**New**
- **Slate**, a new look (Settings > Appearance > Theme pack, or Desktop skin): cool near-black with your wallpaper's accent colour (ice blue without one), and **Slate Light** for the day when light and dark follow your desktop or the clock. Narrow icon sidebar, condensed headings, the sidebar's and toolbar's icons on coloured tiles like the stores', an accent ring on the page you are on, an accent outline on the cover under the pointer, a thin store-colour strip under each cover, a slimmer Continue playing row, and sharper buttons and cards. TV mode has a Slate look too (Settings > TV mode's look).
- **Undo pack**: picking a theme pack remembers what it changed, and Undo pack puts it all back.
- **Sidebar** (Settings > Appearance): put the stores in your own order, and hide what you do not use. All games always stays.
- **Health check > Copy a report**: Cornerplay's version, your PC and every check, ready to paste into a bug report.
- **Proton log > Copy a report**: the game, your PC, how it was started and what the log says. Paths and your user name are shortened, and a game's environment values are never included.

**Better**
- Theme pack tiles show their colours (they were plain white).
- A theme pack or desktop skin now shows at once when light and dark follow your desktop or the clock. Before, the pick could look like it did nothing.
- Prism Launcher has its own cyan-teal tile; its green looked like Xbox's.
- Screen readers can now reach the game cards, the sidebar and the icon-only buttons, each with a name.
- Missing artwork is remembered for a week, so it is not asked for again on every start.
- A little less memory and a slightly quicker start: seven rarely used dialogs are built the first time you open them.

**Fixed**
- Starting Cornerplay a second time while the first copy was still opening ran two copies at once, sharing the same settings. A second start now always hands over to the copy that is running.
- Settings tabs scrolled on into empty space past their last setting.
- Windows: closing a game could freeze the window for a moment.
- The Mods page could freeze for a few seconds when checking Nexus Mods links.

## 0.28.0 (2026-12-02)

### Install this one by hand

**0.28.0 is signed with a new key, so the updater in 0.27.0 and older will refuse it** ("not signed by Cornerplay's key"). The old key was lost. Download `cornerplay.run` (Linux) or `cornerplay-windows-setup.exe` (Windows) below and install it over your current copy once. Settings and games are kept. From 0.28.0 on, updates work as before.

You can check a download by hand (the key is `PUBLIC_KEY` in `cornerplay/updates.py`, also in `tools/sign-release.sh`).

**New**
- **Installed** tab in the sidebar: the games on this PC, from every store. It is the only place for that filter now; the "Installed only" switch is gone from View, the search chips and the command palette.
- **Health check on Windows**: a Graphics card row (driver, and whether Vulkan finds a GPU) and Controller access (XInput, SDL and Windows' device list instead of udev and /dev/uinput). Linux-only rows (Proton, umu, NTSYNC, file and memory limits) no longer show.

**Better**
- Mouse wheel scrolls 6 lines a notch instead of 3 (a desktop that sets its own count is left alone).
- Windows: no "Vulkan has no GPU" warning before every Epic or GOG game.

**Fixed**
- Steam's "Launching..." window showed up right before the game. Steam games started from Cornerplay are now kept out of sight until the game's own window is there.
- Hyprland (Lua): hidden windows were never seen as hidden (" silent" had become part of the workspace's name).
- Two store-tool downloads at once (the Download button during the installer's run) could fail with "No such file or directory: nile.part".


