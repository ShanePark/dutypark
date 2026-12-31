<p align="center">
  <a href="https://apps.apple.com/us/app/dutypark/id6801560782">
    <img src="frontend/public/apple-touch-icon.png" width="120" alt="Dutypark app icon">
  </a>
</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/dutypark/id6801560782"><img src="https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-app-store/black/en-us?size=250x83" width="144" alt="Download on the App Store"></a>
  <br>
  <sub>Also available on the <a href="https://dutypark.o-r.kr/">web</a></sub>
</p>

# Dutypark

[한국어](README.ko.md) | **English**

> A social calendar for shifts, schedules, and the people who matter.

I built Dutypark after my wife, a shift worker, forgot a shift and showed up late. Now our whole family uses it every day. Dutypark brings work schedules and everyday plans into one calendar, with sharing controls for friends, family, and teams.

## Highlights

- Organize shifts and schedules in a color-coded monthly calendar
- Share each schedule as public, friends, family, or private, and tag friends
- Manage team rosters and import supported Excel duty schedules
- Keep track of Todos, D-Days, search results, and notifications
- Use cached Calendar and Todo data offline in the native iPhone app

For a fuller product tour, visit the [Dutypark website](https://dutypark.o-r.kr/) or the App Store page above.

## Repository

- `src/` — Kotlin and Spring Boot backend
- `frontend/` — Vue 3, TypeScript, and Vite web app
- `ios/` — native SwiftUI iPhone app
- `shared/` — Korean and English message catalog shared by the web and iOS apps ([`shared/i18n/README.md`](shared/i18n/README.md))
- `docs/` — demo, App Store asset, and operations docs

The service uses MySQL with Flyway migrations. See [`frontend/README.md`](frontend/README.md), [`ios/README.md`](ios/README.md), and [`docs/app-store/README.md`](docs/app-store/README.md) for platform-specific details.

## Local development

Requirements: JDK 25, Node.js 26.x (LTS), and Docker. iOS development additionally requires Xcode 26+.

The `dev` profile reads `src/main/resources/application-dev.yml`, which is git-ignored. Create it with `spring.datasource.url: jdbc:mysql://localhost:3307/dutypark` and local paths for `dutypark.log.path` and `dutypark.storage.root`, and set the `JWT_SECRET` environment variable to a Base64-encoded key of at least 32 bytes.

```bash
# Terminal 1
cd dutypark_dev_db
docker compose up -d

# Terminal 2 (from the repository root)
./gradlew bootRun --args='--spring.profiles.active=dev'

# Terminal 3 (from the repository root)
cd frontend
npm install
npm run dev
```

The web app runs at [http://localhost:5173](http://localhost:5173) and proxies API requests to the backend at `http://localhost:8080`.

## Deployment

Only pushes to `main` deploy to production. See [SSH setup](docs/deployment-security.md) and the [blue-green deployment and rollback guide](docs/blue-green-deployment.md).

## License

[MIT](LICENSE)
