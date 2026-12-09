# MyDB

• MyDB 첫 공식 출시
• 모바일에서 데이터베이스(MySQL, MariaDB 등)에 안전하게 직접 연결
• 사용자 정의 SQL 쿼리 실행 및 실시간 결과 조회
• 테이블 목록, 스키마 구조 및 레코드 간편 탐색, Dump, Restore
• 보안 강화: 모든 DB 접속 정보는 오직 기기 로컬에만 안전하게 암호화 보관
• 성능 최적화 및 안정성 향상


• Initial release of MyDB.
• Connect directly to your databases (MySQL, MariaDB, etc.) securely from mobile.
• Execute custom SQL queries and view real-time results.
• Browse database tables, schemas, and records easily.
• All connection data is stored strictly on your local device.
• Performance improvements and bug fixes.

## 📱 버전정보
### V1.0.8 광고정책 업그레이드

## 📱 주요 기능

## 🛠 실행 및 빌드 방법

### 1. 개발 모드 실행
```bash
flutter run
flutter run | Select-String "simlog"
flutter build appbundle --release
```

### 2. 안드로이드 APK 빌드
```
키등록
keytool -genkey -v -keystore "android\app\upload-keystore.jks" -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload -storepass [password] -keypass [password] -dname "CN=NongSaOn, OU=Dev, O=NongSaOn, L=Gangneung, ST=Gangwon, C=KR"

bash
flutter build apk --release
플레이스토어 배포용
$env:SKIP_JDK_VERSION_CHECK = 'true'; flutter build appbundle --release
```

### 3. 프로젝트 검증
```bash
flutter analyze
flutter test
```
