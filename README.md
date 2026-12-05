# 농사온 (NongsaonApp)

Flutter 기반 웹뷰(WebView) 하이브리드 모바일 애플리케이션입니다.  

## 📱 주요 기능

1. **하이브리드 웹뷰 연동**
   - SSH 터널링 A => B 형태로 A서버 경유 문제 해결중

---

## 🛠 실행 및 빌드 방법

### 1. 개발 모드 실행
```bash
flutter run
flutter run | Select-String "simlog"
```

### 2. 안드로이드 APK 빌드
```
키등록
keytool -genkey -v -keystore "$env:USERPROFILE\upload-keystore.jks" -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload -storepass ssk1629!@# -keypass ssk1629!@# -dname "CN=NongSaOn, OU=Dev, O=NongSaOn, L=Gangneung, ST=Gangwon, C=KR"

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
