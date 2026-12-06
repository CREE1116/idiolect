<p align="center">
  <img src="assets/AppIcon.svg" width="112" height="112" alt="Idiolect Logo" />
</p>

<h1 align="center">Idiolect (개인어)</h1>

<p align="center">
  <b>내 말귀를 점점 알아듣는 1인용 로컬 macOS Push-to-Talk 음성 입력기</b><br/>
  Swift 6 AppKit/SwiftUI · Zero-Dependency Rust Core · Custom MLX Speech-LLM (`Idiolect-ASR 0.6B`)
</p>

---

## 핵심 특징

### 1. 2-모드 온디바이스 음성 인식
- **기본 · Apple 온디바이스 (`0 MB`)**: 별도 모델 없이 macOS 내장 온디바이스 음성 인식 + `<1ms` Rust 1층 후처리로 즉시 동작합니다.
- **고급 · Idiolect-ASR 0.6B (`~960 MB` 8-bit MLX)**: `Qwen3-ASR-0.6B`를 한국어·한영 혼용 받아쓰기(군더더기 제거 + 문장부호 + `vocab=` 바이어싱)에 맞춰 1-Pass로 파인튜닝한 전용 로컬 모델입니다.
  - **하이브리드 실시간 자막 + Top-5 음운 라우터**: 녹음 중 0MB Apple 음성 인식이 노치 HUD에 실시간 자막을 띄우고, 발화 종료 시 Rust `<0.5ms` 음운 유사도 라우터(`select_relevant_vocab`)가 이번 문장에 실제로 들어있을 확률이 높은 **상위 5개 어휘**만 선별해 모델에 주입합니다.

### 2. 쓸수록 알아서 똑똑해지는 무의식 개인화
- **어휘 사전 (`앱별` → `공용`, App-Corpus TF-IDF)**:
  - 각 앱을 문서(Document), 전체 사용 앱을 코퍼스로 보는 **앱 코퍼스 TF-IDF**로 유의미하게 반복되는 전문용어·고유명사를 해당 앱의 어휘 사전에 자동 편입하고, 여러 앱에서 공통으로 반복되는 어휘는 `공용`으로 자동 승격합니다.
- **치환 단어장 (`앱별` → `공용`, 무음 사후 수정 학습)**:
  - 받아쓰기 직후 오타나 영문 표기(`수파베이스 → Supabase`, `애별 → 앱별`)를 고치면 묻지 않고 해당 앱의 치환 단어장에 자동 반영됩니다. 다른 앱에서도 같은 수정이 반복되면 `공용`으로 승격됩니다.
  - 한글 자모 + 연음 정규화 + 한영 음차 유사도로 단순 생각 변경(`파스타 → 삼겹살`, `화요일 → 목요일`)은 자동 차단합니다.
  - 새로 추가된 항목은 직접 확인하기 전까지 `NEW` 배지로 조용히 알려줍니다.
- **내 발음·말투·습관 적응 (Personal LoRA `r=4`)**:
  - 온보딩 5문장 보이스 캘리브레이션 또는 사후 수정 시 원본 음성은 즉시 폐기하고 익명화된 `audio_tower` 특징만 추출해 로컬에서 `r=4` Personal LoRA를 적응시킵니다.

### 3. macOS 하드웨어 크래프트
- **MacBook Dynamic Notch HUD**: 물리 노치에서 부드럽게 펼쳐지는 미니멀 다크 HUD (120Hz 스프링, 실시간 파형·자막).
- **블루투스 헤드폰 A2DP 스테레오 보호**: 순수 CoreAudio HAL(`AudioDeviceCreateIOProcIDWithBlock`)로 내장 마이크에서 직접 수음해 블루투스 이어폰/헤드폰 음질이 모노(HFP)로 떨어지지 않습니다.
- **단축키 비간섭 PTT**: 기본 `오른쪽 Option` 홀드(140ms 그레이스 윈도우, `Esc` 즉시 취소) + 클립보드 무손실 복원 삽입.
- **라이트/다크 모드 자동 추종**: 라이트 모드(웜 아이보리 + 잉크 블랙 아웃라인)와 다크 모드(웜 차콜 + 아이보리 아웃라인)를 시스템 설정에 맞춰 자동 전환합니다.

---

## 프로젝트 구조

```text
├── Sources/IdiolectApp/          # Swift 6 네이티브 macOS 앱 (AppKit/SwiftUI, CoreAudio HAL, AX, MLX 클라이언트)
├── crates/idiolect-core/         # 외부 크레이트 0개 Rust 정적 라이브러리 (한영 치환, 연음/퍼지 매칭, TF-IDF/음운 라우터, SQLite, AEC)
├── scripts/
│   ├── build_app.sh              # Rust 테스트/빌드 + Swift 6 릴리즈 빌드 + .app 번들 패키징 + 코드서명
│   └── idiolect_asr_daemon.py    # 전용 로컬 MLX 상주 데몬 (8-bit 추론, 유휴 슬립, Personal LoRA 학습)
├── training/idiolect-asr/        # Idiolect-ASR 0.6B 데이터셋 구축, LoRA SFT, 평가 및 MLX 8-bit 내보내기 파이프라인
└── assets/                       # AppIcon.svg / AppIcon.icns 브랜드 에셋
```

---

## 빌드 및 실행

### 요구 사항
- macOS 15+ (Apple Silicon 권장)
- Xcode Command Line Tools (`swift` 6.0+)
- Rust toolchain (`cargo`)

```bash
# 1. Rust 코어 단위 테스트 (22개)
cargo test --workspace

# 2. 통합 빌드 및 dist/Idiolect.app 패키징
./scripts/build_app.sh

# 3. FFI 및 파이프라인 셀프 테스트 (8개 항목)
./dist/Idiolect.app/Contents/MacOS/IdiolectApp --self-test

# 4. 앱 실행
open ./dist/Idiolect.app
```

> **권한 안내**: 처음 실행 시 macOS **손쉬운 사용(Accessibility)**, **마이크**, **음성 인식** 권한 허용이 필요합니다. 모든 개인화 데이터는 로컬(`~/Library/Application Support/Idiolect/`)에만 저장됩니다.
