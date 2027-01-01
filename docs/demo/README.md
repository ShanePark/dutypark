# Local demo data and avatar provenance

This directory contains the local-only demo avatars used by the real-app
screenshot workflow. Demo accounts and content must never be created in the
production service.

## Seed the demo data

The seed scripts are the reference for the teams, members, duty rosters and
colors, schedules, to-dos and D-Days they create, and for the checks that keep
them away from any other database. Run either with `--help` first.

| Script | Creates |
|:-------|:--------|
| [`seed-local-demo-accounts.sh`](../../backend/scripts/seed-local-demo-accounts.sh) | Korean teams, loginable members, duty types |
| [`seed-local-demo-content.sh`](../../backend/scripts/seed-local-demo-content.sh) | Everything: runs the account seed, adds the English teams, uploads the avatars, then creates the content of both locales |

1. Start [development MySQL](../../deploy/dev-db/docker-compose.yml) with
   `(cd deploy/dev-db && docker compose up -d)` from the repository root.
   Compose initializes `dutypark`. Create and migrate a separate `dutypark_demo` database on `127.0.0.1:3307` for the demo.
   Do not change the constants in the scripts to point anywhere else.
2. Run a backend connected to that database. Use port `8081` to leave a normal
   development backend on `8080` alone.
3. Run the seed commands from the repository root.

```sh
DUTYPARK_DEMO_API_BASE_URL=http://127.0.0.1:8081 \
  backend/scripts/seed-local-demo-content.sh --dry-run
DUTYPARK_DEMO_CONFIRM=1 \
  DUTYPARK_DEMO_API_BASE_URL=http://127.0.0.1:8081 \
  backend/scripts/seed-local-demo-content.sh
```

Re-running replaces only the content of the demo teams. Create anything extra
through the app or its API: do not insert notification JSON or profile-photo
paths directly into the database.

The fixture is pinned to the `2026-12-23` (Asia/Seoul) capture date, and its
first D-Day is 2026-12-28. Before a later capture, move the dates in the content
script forward so Home shows the current day and the D-Days stay in the future.
The Korean Calendar and Team captures show the current month. The English
Calendar, Team, and D-Day captures need a month without Korean public holidays,
so that they show no Korean labels. December has Christmas, so they show
November 2026. When the English month changes, set the same month in
`ios/DutyparkUITests/DemoAppStoreCaptureUITests.swift`, which selects and checks
it.

## Capture the screens

The capture commands are in
[`docs/app-store/README.md`](../app-store/README.md). The iOS capture test signs in
to the demo accounts itself. Its `-capture-demo-local-only` launch argument makes
the app refuse any API endpoint that is not on localhost.

Record the capture date, locale, build, device, and endpoint in the capture
manifest.

## ImageGen provenance

Each avatar was generated in a separate ImageGen call using this shared prompt
prefix and style contract. The bracketed clause was replaced for each file:

```text
Square 1:1 kawaii 3D clay character avatar, [character clause], warm friendly
expression, simple solid pastel background, centered face and shoulders, clean
silhouette, no text, no letters, no logos, high contrast, consistent soft
studio light, Dutypark brand palette coral #FF7B73, teal #20B8B0, sunny yellow
#FFC857, navy #1F2937.
```

| File | Character clause and visual intent |
|:-----|:------------------------------------|
| `seoa-moon-rabbit.png` | Coral-hooded calendar moon rabbit with a tiny teal calendar and yellow crescent accent; friendly owner mascot. |
| `jiwoo-coral-bear.png` | Soft coral bear with a calm, dependable expression and a small teal/yellow planner accent. |
| `doyoon-night-owl.png` | Navy night owl with a gentle sleepy smile and a small moon/calendar cue for late-shift planning. |
| `harin-sunny-puppy.png` | Sunny yellow puppy with bright, welcoming energy and coral/teal accessory accents. |
| `minjun-teal-fox.png` | Teal fox with a curious, organized expression and a coral planner detail. |
| `yuna-mint-cat.png` | Mint-teal cat with a warm smile and a yellow calendar charm. |
| `taeo-lavender-otter.png` | Lavender otter with a relaxed, collaborative expression and restrained Dutypark accent colors. |
| `nari-peach-red-panda.png` | Peach/red-panda character with a cheerful, creative expression and teal/yellow details. |

The generated avatar files are 1254x1254 PNGs and are intended for the
profile-photo upload flow. ImageGen was used only for the character artwork;
the app's UI, text, status bar, account data, and notification contents remain
real captured application output.

The App Store outer artwork follows a separate edit/generation contract:

```text
Preserve the supplied app UI screenshot pixel-for-pixel; do not redraw, correct,
translate, or replace any text, icons, status bar, or data. Add only a restrained
coral-to-cream outer marketing canvas, tiny calendar/moon mascot stickers near
the outer margin, a rounded device-frame edge, and large empty safe areas for
deterministic headline text. No text in the generated layer.
```

The generated decorative files are:

- [`coral-cream-canvas.png`](../app-store/generated/coral-cream-canvas.png) —
  coral-to-cream outer background;
- [`calendar-moon-sticker.png`](../app-store/generated/calendar-moon-sticker.png) —
  small calendar/moon mascot sticker.

The deterministic compositor places headlines and captured UI after generation.
Generated artwork must remain outside the UI content and must never fabricate a
feature state or localized copy.
