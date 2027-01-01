<p align="center">
  <a href="https://apps.apple.com/kr/app/dutypark/id6801560782">
    <img src="frontend/public/apple-touch-icon.png" width="120" alt="Dutypark 앱 아이콘">
  </a>
</p>
<p align="center">
  <a href="https://apps.apple.com/kr/app/dutypark/id6801560782"><img src="https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-app-store/black/ko-kr?size=250x83" width="156" alt="App Store에서 다운로드하기"></a>
  <br>
  <sub><a href="https://dutypark.o-r.kr/">웹</a>에서도 사용할 수 있어요</sub>
</p>

# Dutypark

**한국어** | [English](README.md)

> 근무와 일정, 소중한 사람들을 위한 소셜 캘린더

교대근무를 하는 아내가 근무를 깜빡해 지각한 일을 계기로 만든 앱이에요. 지금은 가족 모두가 매일 쓰고 있어요. Dutypark은 근무표와 일상의 약속을 하나의 캘린더에서 관리하고, 친구·가족·팀과 필요한 일정만 나눌 수 있는 서비스예요.

## 주요 기능

- 근무와 일정을 색상별 월간 캘린더로 관리
- 일정마다 전체·친구·가족·비공개 범위를 선택하고 친구를 태그
- 팀 근무표를 함께 확인하고 지원되는 엑셀 근무표를 일괄 등록
- 할 일, 디데이, 검색, 알림으로 일상을 정리
- 네이티브 iPhone 앱에서 캐시된 캘린더와 할 일 데이터를 오프라인으로 확인

더 자세한 서비스 소개는 [Dutypark 홈페이지](https://dutypark.o-r.kr/)와 App Store에서 확인할 수 있어요.

## 저장소 구성

- [`backend/`](backend/) — Kotlin·Spring Boot API, Gradle 빌드, [데모 데이터 스크립트](backend/scripts/)
- [`frontend/`](frontend/) — Vue 3·TypeScript·Vite 웹 앱
- [`ios/`](ios/) — SwiftUI 기반 iPhone 앱과 [App Store 스크린샷 도구](ios/scripts/app-store/)
- [`shared/i18n/`](shared/i18n/README.md) — 웹과 iOS가 함께 쓰는 한국어·영어 문구와 생성 도구
- [`deploy/`](deploy/) — [개발용 MySQL](deploy/dev-db/), 운영용 Compose 설정, 배포 스크립트와 테스트, [블루그린 배포 리허설](deploy/rehearsal/)
- [`docs/`](docs/) — 데모, App Store 에셋, 운영 문서

데이터베이스는 MySQL과 Flyway 마이그레이션을 사용해요. 플랫폼별 상세 내용은 [`frontend/README.md`](frontend/README.md), [`ios/README.md`](ios/README.md), [`docs/app-store/README.md`](docs/app-store/README.md)를 참고하세요.

## 로컬 개발

JDK 25, Node.js 26.x (LTS), Docker가 필요해요. iOS 개발에는 Xcode 26+가 추가로 필요해요.

[개발용 Compose 설정](deploy/dev-db/docker-compose.yml)은 `dutypark_dev_db` 프로젝트에서 MySQL만 실행해요. 호스트의 `3307` 포트를 `dutypark-dev-db` 컨테이너의 `3306` 포트에 연결하고 데이터는 `deploy/dev-db/data/`에 저장해요. 운영 환경은 [별도 Compose 설정](deploy/docker-compose.infra.yml)을 사용해요.

**기존 개발 환경을 옮길 때** `git pull`을 해도 Git이 추적하지 않는 파일은 이전 위치에 남아요. 먼저 로컬 DB를 정지하고 백업하세요. 파일 소유자와 권한을 유지하고 대상 경로의 기존 데이터는 덮어쓰지 마세요.

- `src/main/resources/`에 `application-dev.yml`이나 `spy.properties`가 있으면 `backend/src/main/resources/`로 옮기세요. IDE에서 Gradle 프로젝트도 `backend/`로 다시 연결하세요.
- MySQL이 정지된 상태에서 `dutypark_dev_db/data/`를 `deploy/dev-db/data/`로 옮긴 뒤 처음 실행하세요. 대상에 데이터가 있다면 두 사본을 따로 보관하세요.
- 로컬 단일 앱 Compose 환경을 썼다면 해당 서비스를 정지한 뒤 루트의 `.env`는 `deploy/.env`로, `data/`의 로컬 데이터는 `deploy/data/`로 옮기세요.

`dev` 프로필은 git에 올리지 않는 `backend/src/main/resources/application-dev.yml`을 읽어요. 이 파일을 만들어 `spring.datasource.url: jdbc:mysql://localhost:3307/dutypark`와 로컬 `dutypark.log.path`, `dutypark.storage.root` 경로를 지정하고, `JWT_SECRET` 환경 변수에는 32바이트 이상을 Base64로 인코딩한 값을 설정하세요.

```bash
# 터미널 1 (저장소 루트에서)
cd deploy/dev-db
docker compose up -d

# 터미널 2 (저장소 루트에서)
cd backend
./gradlew bootRun --args='--spring.profiles.active=dev'

# 터미널 3 (저장소 루트에서)
cd frontend
npm install
npm run dev
```

개발 DB를 정지하려면 저장소 루트에서 `(cd deploy/dev-db && docker compose stop mysql)`을 실행하세요.

웹 앱은 [http://localhost:5173](http://localhost:5173)에서 실행되고, API 요청은 `http://localhost:8080`의 백엔드로 프록시해요.

저장소 루트에서 `(cd backend && ./gradlew build)`로 백엔드를 빌드하고 `python3 -m unittest discover -s deploy/tests`로 배포 도구를 테스트할 수 있어요.

## 배포

`main`에 푸시할 때만 운영 환경에 배포해요. [SSH 호스트 키 등록](docs/deployment-security.md)과 [블루그린 배포 및 롤백 절차](docs/blue-green-deployment.md)를 참고하세요.

## 라이선스

[MIT](LICENSE)
