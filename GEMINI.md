# Flutter & Android Project Rules (GEMINI.md)

이 파일은 Flutter 기반 안드로이드 앱 개발 시 AI 어시스턴트(Gemini)가 반드시 지켜야 할 **절대 금지 사항**입니다.

## 1. [CRITICAL] 시간 낭비 유발 명령어 실행 금지 (Performance & Workflow)
- **전체 프로젝트 `flutter analyze` 자동 실행 금지:** 코드를 수정할 때마다 습관적으로 프로젝트 전체에 `flutter analyze`를 실행하지 마세요. 정적 분석이 꼭 필요하다면 수정한 특정 파일만 지정(`flutter analyze lib/경로/파일명.dart`)하거나, 사용자가 명시적으로 요청할 때만 실행하세요.
- **임의 빌드 및 테스트 실행 금지:** `flutter build`, `flutter test`, `./gradlew` 등 시간이 오래 걸리는 빌드 및 전체 테스트 명령어를 허락 없이 실행하지 마세요.
- **불필요한 `flutter pub get` / `clean` 금지:** `pubspec.yaml`을 수정하지 않았다면 `flutter pub get`이나 `flutter clean`을 실행하지 마세요.

## 2. Flutter / Dart 코드 수정 금지 사항
- **요청하지 않은 리팩토링 및 포맷팅 금지:** 지시받은 위젯이나 로직 외에 기존 코드의 구조, 상태 관리 방식, 변수명을 임의로 갈아엎지 마세요.
- **Linter 경고 임의 무시 금지:** 경고를 없애기 위해 `// ignore:` 또는 `// ignore_for_file:` 주석을 임의로 추가하지 마세요.
- **코드 생성(Code Generation) 파일 직접 수정 금지:** `*.g.dart`, `*.freezed.dart` 등 자동 생성되는 파일은 절대 직접 수정하지 마세요.

## 3. 안드로이드 네이티브 및 패키지 설정 보호
- **핵심 설정 파일 임의 수정 금지:** 
  - `pubspec.yaml` (패키지 추가, 버전 업그레이드/다운그레이드 금지)
  - `android/app/build.gradle` (또는 `build.gradle.kts`), `settings.gradle` (SDK 버전, Gradle 버전 임의 변경 금지)
  - `AndroidManifest.xml` (권한, 인텐트 필터 등 임의 수정 금지)
  - 위 파일들의 수정이 필요할 경우 직접 고치지 말고 수정할 내용만 제안하세요.
- **인증 및 보안 파일 접근/수정 금지:** `google-services.json`, `local.properties`, `key.properties`, `*.jks` 등 키 및 환경 설정 파일은 절대 건드리지 마세요.

