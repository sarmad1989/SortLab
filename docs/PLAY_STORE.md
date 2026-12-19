# Publishing Sort Lab on Google Play

| | |
|---|---|
| Package | `com.sarmad.sortlab` (permanent) |
| Release file | `D:\Android\releases\sortlab-<version>+<build>.aab` from `tools\build-release.ps1` |
| Upload key | `D:\Android\keys\sortlab-upload.jks` (alias `upload`; password in `sortlab-secrets.txt`). **Back up both.** |
| Privacy policy | https://sortlab-501644792458.asia-south1.run.app/privacy |
| Account deletion | https://sortlab-501644792458.asia-south1.run.app/delete-account |
| Contact email | sarmad.rehman89@gmail.com |
| Ads | 1.0.0: none. **1.1.0+: Google AdMob** (app `ca-app-pub-1071035360642387~8226663624`; units: Menu banner `/4710712561`, After match `/4703632842`, Rewards `/2012609064`). Play builds us e real units (`REAL_ADS=true` in `tools\build-release.ps1`); every other build shows Google test ads. |
| app-ads.txt | https://sortlab-501644792458.asia-south1.run.app/app-ads.txt (set that site as the **Website** in Store settings) |

## Ads switch-over (from version 1.1.0)

Before sending 1.1.0 (the first build with ads) for review, change in Play Console:
- **App content → Ads:** *Yes, my app contains ads*.
- **App content → Advertising ID:** *Yes*; purposes **Advertising or marketing** and **Analytics**.
- **Data safety → Data types:** also tick **Device or other IDs** (collected **and shared** with Google AdMob; purposes Advertising or marketing, Analytics, Fraud prevention). The "Is data shared" answer becomes **Yes**.
- **Store settings → Store listing contact details → Website:** `https://sortlab-501644792458.asia-south1.run.app` (AdMob reads `/app-ads.txt` from it).
- After the public launch: AdMob → Apps → Sort Lab → App settings → **Add app store details** to link it to Google Play.

## 1. Create the app
Play Console → **Create app**
- App name **Sort Lab** · Default language **English (United States)** · **Game** · **Free**
- Tick both declarations → **Create app**

## 2. Set up your app (Dashboard → "Set up your app")

**Privacy policy:** the privacy URL above.

**App access:** *All functionality is available without any access restrictions.* Guests play instantly; no login is needed.

**Ads:** *No, my app does not contain ads.*

**Content rating** (IARC questionnaire) → Category **Game**
- Violence, fear, sexuality, language, controlled substances, crude humour, gambling: **No** to all
- **Do users interact or exchange content?** **Yes.** Display names are visible, players can send fixed emotes and friend requests. There's no free-text chat.
- Shares users' location: **No** · Digital purchases: **No** · Unrestricted internet / web browsing: **No**
- Expected result: Everyone / PEGI 3 with "Users Interact".

**Target audience:** ages **13–15, 16–17, 18+** (not under 13).
- "Could your store listing unintentionally appeal to children?" → **No.** The listing is a puzzle game, without cartoon characters aimed at kids.

**News app:** No · **Government app:** No · **Financial features:** none · **Health:** none.

**Advertising ID:** *No, my app does not use advertising ID.*

**Data safety:**
- Collects or shares any required user data? **Yes**
- Encrypted in transit? **Yes**
- Way for users to request deletion? **Yes.** Use the deletion URL above (also in-app: Profile → Delete account).
- Data types collected (**none shared** with third parties; Google Cloud and Neon are service providers, which Play doesn't count as sharing):

| Category → type | Collected | Optional? | Purposes |
|---|---|---|---|
| Personal info → **Email address** | Yes | **Optional** (only if the user links Google) | Account management |
| Personal info → **User IDs** (guest account ID, display name, friend code) | Yes | Required | App functionality, Account management |
| App activity → **App interactions** (moves, match results, rating, tournament attempts) | Yes | Required | App functionality, Fraud prevention / security |
| App activity → **Other user-generated content** (report details, display name) | Yes | Optional | App functionality, Fraud prevention / security |
| Location, Financial, Health, Messages, Photos, Audio, Files, Calendar, Contacts, Web history, Device IDs, Crash logs | No | | |

- Is data processed ephemerally? **No.** Is collection required? Answer per row as above.

**App category:** Games → **Puzzle**. Store settings contact email: the contact email above.

## 3. Store listing (Grow → Store presence → Main store listing)

**App name** (30): `Sort Lab` — option: `Sort Lab: Play with Friends` (27)

**Short description** (80):
```
Race your friends in live ball-sort battles. Sort colors faster to win!
```
Alternative (74): `Live ball-sort battles with friends, 120+ levels with stars & endless mode`

**Full description:**
```
Challenge your friends in Sort Lab – the ball-sort puzzle you play against each other, live!

👥 PLAY WITH FRIENDS
• Add friends with a short friend code
• Create a private room and invite friends straight into it
• Race 1 vs 1 or with up to 4 players on the very same puzzle
• Watch your opponent's board fill up live as you play
• Quick chat and instant rematch
• Friends leaderboard: see who is the real sorting champion

⚔️ RACE ONLINE
• 1 vs 1 and 4-player battles against players worldwide
• Everyone gets exactly the same puzzle – the fastest correct solve wins
• Matched with players of similar skill, in your region first
• Climb the leagues and earn coins with every win
• Fair play: every move is checked by our server

🧪 SOLVE AT YOUR OWN PACE
Tap a tube to pick up the top ball, tap another to drop it. A ball can only go on an empty tube or on a ball of the same color. Fill every tube with a single color to win.
• 120 levels from Warm-up to Expert, every one guaranteed solvable
• ⭐ Earn 1–3 stars on every level – beat the par moves for a perfect score
• ∞ Endless mode: keep going after level 120 with bigger boards and taller tubes
• Stuck? Use a hint, undo, or add an extra tube
• Smooth, satisfying ball animations – and it works offline too

🎁 EVERY DAY
• Daily gift with streak bonuses and daily missions
• Optional daily reminders so you never miss a gift or challenge
• 22 achievements and player levels
• Shop: new ball, tube and background styles

🏆 TOURNAMENTS
• Daily Challenge and Weekly Cup on one shared puzzle
• Best time wins coins
• Global and friends rankings

No sign-up needed – start playing instantly as a guest.
```

**Graphics:**
- App icon 512×512: `app/branding/play-store-icon-512.png`
- Feature graphic 1024×500: `app/branding/feature-graphic-1024x500.png`
- Phone screenshots: at least 2, ideally 4–6, aspect ratio ≤ 2:1. Suggested: level select, a level in progress, the multiplayer lobby, a live battle with progress bars, results, tournaments. Take them on the phone, put them in `app/branding/screenshots/` (git-ignored, may show real names), then frame them to 1080×1920 (ask Claude; same approach as English Adventure's `make_screenshots.py`).

## 4. Release: closed testing first (required for new personal accounts)

New personal developer accounts must run a **closed test with at least 12 testers opted in for 14 consecutive days** before applying for production.

1. Test and release → Testing → **Closed testing** → Create track (e.g. "Alpha") → **Testers**: add the email list or Google Group (you can reuse English Adventure's group).
2. **Countries:** all, or pick yours.
3. **Create new release** → Play App Signing: **Use Google-generated key** (recommended) → upload the `.aab` → release name `1.0.0` → release notes:
   ```
   First release: 120 levels, online 1v1 and 4-player battles, friends, private rooms, daily and weekly tournaments.
   ```
4. **Review release** → **Start rollout to Closed testing** → **Send for review** (Publishing overview).
5. After approval: Closed testing → Testers → **Copy link** and send it to testers. Each must open it and tap *Become a tester*, then install from Play.
6. After 14 days with 12+ testers: Dashboard → **Apply for production** → answer the questions → then release the same build to Production.

## 5. Google sign-in (later, optional)
After the first upload, Play Console → **Test and release → App integrity → App signing**: copy the **App signing key SHA-1**. Then in Google Cloud Console → Credentials, add an **Android OAuth client** for `com.sarmad.sortlab` with that SHA-1, plus a **Web client**. Set `Google__ClientIds__0` on Cloud Run and build with `--dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>`. Until then the Google buttons stay hidden.

## Updates
```powershell
powershell -ExecutionPolicy Bypass -File "D:\SortChellenge Online\tools\build-release.ps1" -Version 1.0.1
```
This bumps the build number automatically. Upload the new `.aab` to the same track.

## Moderating reports
Reports land in the `player_reports` table (Neon → sortlab → SQL Editor):
```sql
select created_at, reason, reported_name, details, reported_id from player_reports where status = 'open' order by created_at desc;
-- rename an offensive player and close their reports:
update players set display_name = 'Player_' || floor(random()*9000+1000)::int where id = '<reported_id>';
update player_reports set status = 'actioned' where reported_id = '<reported_id>';
```
