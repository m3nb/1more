# 1More: full project brief for Claude Code

You are taking over an existing project: **1More**, a push-your-luck number card game I designed, built in Flutter, playable offline against the computer, pass-and-play on one device, and online with friends in rooms. Everything below describes the game as it exists today, how it was built, and how I like to work. Read all of it before changing anything.

**Talk to me in Arabic (Jordanian dialect).** Code, commit messages, UI text and comments stay in English. My name is Ma'in.

---

## 1. Where everything lives

- **Repository:** https://github.com/m3nb/1more (public, branch `main`). Clone it and work there.
- **Live web version:** https://m3nb.github.io/1more/ (GitHub Pages, deployed by CI on every push to `main`).
- **Local copy on my Windows laptop:** `C:\Users\V I C T U S\Documents\GitHub\1more` (I also use GitHub Desktop).
- **Online backend:** Supabase project `https://zegfvsebcmyynpxlrteg.supabase.co`, region Central EU (Frankfurt). Only Supabase **Realtime broadcast** is used; there are no database tables yet. The publishable key is in `lib/config.dart` on purpose (it is a public client key).
- **Builds:** GitHub Actions (`.github/workflows/build.yml`) builds Android APK, Windows, macOS, iOS (no codesign) and Web, and runs the tests first. Artifacts are downloadable from each Actions run.

---

## 2. The game rules (source of truth)

### Deck (Power cards mode, 93 cards)
- **Number cards (79):** one `0`, one `1`, two `2`s, three `3`s … twelve `12`s (value N appears N times; 0 appears once).
- **Bonus cards (6):** one each of `+2`, `+4`, `+6`, `+8`, `+10`, and one `×2`.
- **Action cards (8):** two each of **Second Chance**, **Flip 3**, **Freeze**, **Negative**.

### Turn flow
- Each round, every player's **first draw is mandatory**.
- After that, on your turn you either **HIT** (draw) or **STAY** (bank your round points and sit out the rest of the round).
- All drawn cards are face up for everyone.
- The round ends when no player is still active. Turn order rotates the starting player each round.

### Busting
- Drawing a number you already hold this round = **BUST**: your round scores **0**.
- **Second Chance** saves you once: the duplicate and the Second Chance card are both discarded and you keep playing. If you draw a second Second Chance while holding one, you must give it to another active player who has none; if nobody qualifies, it is discarded.

### Scoring (order matters)
1. Sum of your number cards.
2. If you hold `×2`, double that sum. **×2 doubles number cards only.**
3. Add `+` cards (not doubled).
4. If you hold **7 different numbers**, add **+15**. You may keep drawing after 7; a duplicate after that busts the whole round including the bonus.
5. A **Negative** on you flips the sign of the result. **Two Negatives cancel out** (negative × negative = positive).
6. **Bust with a Negative on you:** you do NOT score 0. Your pre-bust total (numbers, ×2, + cards) is **deducted**. Example: 5+8+10 = 23, ×2 = 46, Negative, then a duplicate 8 → you stop and lose 46. With an extra +4 it would be −50.

### Action cards
- **Freeze:** the drawer picks a player **still active in the round** (never someone who already stayed or busted). That player leaves the round keeping their current points. If the drawer is the only active player, it applies to themselves automatically.
- **Negative:** same targeting rule as Freeze (active players only; if the drawer is alone, it lands on them).
- **Flip 3:** the drawer picks an active player (or themselves) who must draw 3 cards in a row. Any action card drawn during the three resolves immediately (the person it hit chooses its target), then the remaining draws continue.

### Winning
- Target score chosen before the game: **200 / 250 / 300 / 350 / 400**.
- Scores accumulate across rounds. When anyone reaches the target at the end of a round, the **highest total wins** (e.g. 320 beats 315). If two players tie for the top above the target, another round is played.
- When the deck runs out, the discard pile from earlier rounds is reshuffled and play continues.
- Players: **2 to 8**.

### Deck modes (`kDeckModes` in `lib/engine/engine.dart`)
| Mode | Name | Contents |
|---|---|---|
| 0 | Power cards | Everything above (93) |
| 1 | No action cards | Numbers + `+` cards + `×2` (85) |
| 2 | Numbers only | Numbers 0–12 (79) |
| 3 | Chaos | Power cards plus the Chaos cards below (107) |

### Chaos cards (mode 3 only)
- **Steal ×2:** take the highest number from a chosen active player that you don't already hold.
- **Swap ×2:** trade your lowest number for their highest (only if it's an upgrade and creates no duplicate on either side).
- **÷2 ×1:** played on a player; their number total is halved (after ×2, before `+` cards).
- **Minus cards −2, −4, −6, −8, −10 (one each):** played on a player; subtracted from their round.
- **One More ×2:** the chosen player draws exactly one card, then is forced to stay.
- **Shield ×2:** kept in hand; blocks the first card another player aims at you, then both are discarded ("BLOCKED!").

Chaos scoring order: numbers → ×2 → ÷2 → `+` cards → minus cards → +15 bonus → Negative sign.

---

## 3. Computer characters (`kPersonas` in `lib/engine/model.dart`, logic in `lib/engine/ai.dart`)

The old Easy/Medium/Hard was replaced by four characters. Their names are **locked** in setup (gold text with a lock icon); only human seats can be renamed. Duplicates become "Rocky 2" etc.

- **Rocky (The Gambler):** keeps drawing until ~48 round points unless the duplicate chance reaches 50%; with a Second Chance he goes to 75. Stays if holding a Negative, or if staying wins the game with 30+. Gives Flip 3 to himself when his duplicate chance is under 20%. **Freezes like Vex** (the leader, only if their round is still ≤ 15). Negative goes to the opponent with the most round points.
- **Sage (The Strategist):** draws only when the expected gain of one more card beats a bar (careful when leading, braver when far behind). Stays when staying wins. Uses the careful default targeting.
- **Vex (The Leader Hunter):** every action card goes at the player with the highest total. Negative on the leader if their round is positive; Flip 3 always on the leader; Freeze the leader only while their round is ≤ 15; never gives a Second Chance to the leader. Chaos attack cards also go to the leader.
- **Hex (The Human Hunter):** aims action cards at **real people** only: Negative on the human with the most round points, Flip 3 on the human most likely to bust, Freeze on the human with the fewest points, gives spare Second Chances to bots. With no humans at the table he plays like Sage.
- Vex and Hex draw/stay with a steady middle rule: stop at ~34 or a 30% duplicate chance (55 with a Second Chance).
- Everyone stops drawing while holding a Negative.

---

## 4. Architecture

Flutter app, single codebase for Android, iOS, Windows, macOS and Web. ~5,000 lines of Dart.

```
lib/
  config.dart            Supabase URL + publishable key, web URL for invite links
  main.dart              Home screen (Start, Daily challenge, Profile & rewards, online create/join, Quick rules)
  profile.dart           Local profile: stats, coins, achievements, daily reward ladder, table themes (shared_preferences)
  engine/
    model.dart           Cards, hands, players, personas, GameState; everything JSON-serialisable
    engine.dart          Rules as a state machine; buildDeck(mode); newGame/newMatch; deck modes
    ai.dart              Computer decisions (draw/stay + target picking per persona)
    seeded.dart          Deterministic RNG so the daily challenge deck is identical on every device
  game/controller.dart   GameController interface; EngineController runs the engine locally, schedules CPU moves and the turn timer
  net/
    room_link.dart       Supabase Realtime channel wrapper ("onemore-<CODE>", broadcast event "msg")
    session.dart         OnlineSession (lobby + room), HostController, GuestController
  ui/
    theme.dart           Colour tokens, 8 player colours, Panel/Label widgets
    effects.dart         Particles (snow/embers), Pulse glow, HitButton, TableBg
    card_view.dart       Card art (gradients per card type, ×2 fire glow, flip-in animation)
    scoreboard.dart      Slim top strip of totals with a crown on the leader
    game_screen.dart     The table, action-card reveal overlay, results, emotes, timer, floating points
    setup_screen.dart    Local setup (players, characters, target, deck mode, CPU speed)
    lobby_screen.dart    Online room lobby
    profile_screen.dart  Coins, daily reward, stats, achievements, table colours
test/engine_test.dart    Rules, scoring, every deck mode, personas, Chaos cards, full simulated games
tool/prepare.sh          Runs `flutter create` for all platforms, then patches names/permissions
.github/workflows/build.yml
```

### Engine design (important)
- `Engine` is a **pure state machine**: it runs until it needs a decision (`state.pending`: `draw`, `turn`, or `target`), then waits for `apply(player, type, target:)`.
- `GameState` serialises fully to JSON. `toJson(hideDeck: true)` sends the remaining deck **sorted** so other devices can compute odds but can't see the draw order.
- `cardsInPlay()` must always equal the deck size (93 / 85 / 79 / 107). Tests assert this after every move across dozens of simulated games. **Keep that invariant.**
- New `CardType` values must be **appended at the end** of the enum: the index travels over the network.
- `evId/evType/evPlayer/evValue` mark big moments (`bust`, `saved`, `seven`, `shield`) so every device shows the same callout.
- `maxRounds` (used by the daily challenge) ends the game after N rounds.

### Online model (host-authoritative)
- The host's device runs the only `Engine`. After every change it broadcasts the full state (`state` message, plus `dl` = ms left on the turn timer). Guests only render and send their own moves (`act`).
- Messages on the channel: `join`, `lobby` (seats, target, deck mode `dm`, turn timer `tt`), `state`, `act`, `leave`, `kicked`, `full`, `closed`, `reclaim`, `emote`.
- Room code: 5 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`. Invite link: `https://m3nb.github.io/1more/?room=CODE` (the home screen pre-fills the code).
- **Seat safety:** the host can hand a silent player's seat to the computer only after **45 seconds** of waiting and a confirmation dialog. The player sees "Take my seat back". A player who reloads and rejoins with the **same name** gets their seat back.
- **Back to room:** when an online game ends, the host presses **Back to room**; everyone returns to the same lobby with the same code, can add/remove players and CPUs, change target, deck mode and timer, then start again. Players who left during the game are dropped. (Local games keep **Play again**.)
- **Turn timer:** host chooses Off / 20 / 30 / 45 s (default 30). On timeout: a mandatory first draw is drawn, a normal turn becomes Stay, a target choice is picked by the AI.
- **Emotes:** 😂 😱 🔥 😈 👏 😭 and phrases ("One more!", "Stop now!", "Nooo!", "Nice one!", "Ouch!", "Too easy"), shown over the sender's seat for 3 s.

---

## 5. Look and feel (current design)

- **Theme:** dark crimson. Background radial glow (`TableBg`) uses the player's chosen table colours. Tokens in `lib/ui/theme.dart` (`C.felt #12050A`, `C.red #E5173F`, `C.saffron #FFC83D`, …).
- **Every player has a fixed colour** (8 colours in `playerColors`): name, seat border, scoreboard chip and target buttons.
- **All players fit on one screen** with no scrolling: seat grid (1 column for ≤3 players on phones, 2 columns for 4–8; 2–4 columns on wide screens). Cards inside a seat shrink to fit.
- **Scoreboard strip** at the top, sorted by total, **crown** on the leader (ties share the crown).
- **Cards:** bold gradients; each number has its own colour with white digits. **×2** is fire coloured with a flame icon and a pulsing orange glow. New cards **flip in** as they arrive.
- **HIT button** (red, gold border) glows and shakes every second; Stay beside it.
- **Action-card reveal:** when an action card is drawn, the screen dims, the card **turns over large in the centre**, with what it does and big colour-coded player buttons to pick a target. Others see "Rocky is choosing…". Cards that resolve on their own show for ~1.7 s.
- **Effects:** Freeze = blue screen with falling snow, and the frozen seat gets an ice overlay and a snowflake (clearly different from a bust). Bust = red seat with a tilted "BUST" stamp and a "BUST!" callout. ×2 = "DOUBLE!" with rising embers. Second Chance save = green callout showing the duplicate next to the Second Chance card ("Duplicate 8!"). Also "SEVEN!" and "BLOCKED!".
- **Floating +N / −N** over a seat when its round points change. Light haptic per card, heavy on bust and HIT.
- The computer pauses ~1.5 s after big moments so callouts don't pile up. Overlays fade in/out; seats animate between states.

---

## 6. Progression (stored per device in `shared_preferences`)

- **Profile & rewards** screen: coins, stats (games, wins, win rate, best round, sevens, busts, daily best).
- **Daily reward ladder:** 10, 15, 20, 30, 40, 60, **200** coins for days 1–7; missing a day resets to day 1.
- **9 achievements** (25 coins each): First Win, Lucky Seven, High Roller (60+ round), From the Ashes (win after being below zero), Regular (10 games), On a Roll (5 wins), Unlucky (10 busts), Three in a Row (3-day streak), Daily Hundred.
- Coins also: +5 per game, +20 per win.
- **Table colours:** Crimson (free), Midnight 150, Emerald 300, Royal 500, Inferno 800.
- **Daily challenge:** solo, 5 rounds, deck mode 1, seeded by the date so everyone gets the same deck that day. Personal best only; there is no global leaderboard yet.
- Stats count only games with exactly one human on this device.

---

## 7. How to build, test and ship

```bash
git clone https://github.com/m3nb/1more && cd 1more
bash tool/prepare.sh        # generates android/ ios/ web/ windows/ macos/ and patches them (these folders are gitignored)
flutter test                # must pass before every push
flutter run -d chrome       # or -d windows / an Android device
```

- `tool/prepare.sh` sets the display name to "1More", adds the Android INTERNET permission and the macOS network-client entitlement. Platform folders are regenerated in CI, so put platform changes in this script, not in committed platform folders.
- Push to `main` → CI runs `flutter analyze` + `flutter test`, then builds all platforms and deploys web to Pages.
- After pushing, **watch the Actions run until it's green** (`gh run list -R m3nb/1more`, `gh run view <id> --log-failed`) and fix failures yourself before reporting back.
- The web build is cached by browsers; tell me to close and reopen the tab to see changes.

---

## 8. History (so you know why things are the way they are)

1. Started as a single HTML page prototype (Arabic UI, working title "سبعة صافي"), then switched fully to **English** and renamed. "Risk" was rejected (Hasbro trademark); "One More" exists as a board game, so the name became **1More** (note: 1MORE is also a headphone brand, so store listings should read "1More: Card Game").
2. The game is close to the commercial game **Flip 7**; the custom **Negative** card and the Chaos set are mine. Never use Flip 7's name, art or branding.
3. Rewritten in Flutter for Android, iPhone, Windows and Mac. Online via Supabase Realtime chosen over Firebase because it works on every platform from one codebase.
4. Iterations, in order: Negative-with-bust rule; Freeze and Negative limited to active players; scoreboard + crown; four characters; locked CPU names; simple **Start** button on home; Rocky's freeze copies Vex; all players on one screen with colours and big action-card reveals; seat take-over bug fixed (it used to happen with one accidental tap); red theme and card effects; HIT button; deck modes; smoother animations; Back to room; Chaos cards; emotes, timer, progression.
5. A 24-second vertical ad video was also made (HTML scenes rendered with Playwright + ffmpeg, original synthesized music).

---

## 9. Things I decided NOT to have (don't add them unless I ask)

- No sound effects or music in the game.
- No interactive tutorial.

## 10. Known gaps / next steps

- Nothing has been visually verified by an AI on a real screen; check layouts on a phone-sized viewport when you change UI.
- No global leaderboard (would need a Supabase table + RLS).
- Stats/coins are device-local; switching devices or clearing browser data loses them.
- Haptics work in the Android app, mostly not in mobile browsers.
- Store release not done: needs app icons, splash, a privacy policy, a Google Play developer account (closed testing period for new personal accounts) and an Apple Developer account for iOS/macOS signing.
- Online play depends on the host staying connected (no host migration).

---

## 11. How I want you to work

- Reply in Arabic, short and clear. Explain non-obvious decisions in one line.
- Make the change, run `flutter test`, commit with a clear message, push to `main`, watch CI until green, then tell me what changed and what I should test on my phone.
- Keep the rules in section 2 exactly as written; if something I ask conflicts with them, ask me before changing a rule.
- Add or update tests in `test/engine_test.dart` for every rules change.
- Don't break the online protocol: guests and host may briefly run different versions, so new JSON fields must have defaults when missing.
- When you're unsure what I mean, ask one short question rather than guessing on something expensive.
