# Balatro for BananaOS

BananaOS의 RG DS / RG DS Plus용 비공식 **듀얼스크린 시험판**. 위 화면에는 블라인드·점수·낼 카드와 결과, 아래 터치스크린에는 손패·주요 버튼·상점·메뉴가 표시되도록 구성했습니다.

| 기기 | 화면별 해상도 |
| --- | --- |
| RG DS | 640 × 480 (4:3) |
| RG DS Plus | 1024 × 768 (4:3) |

두 화면을 각각 4:3으로 렌더링합니다. 16:9 화면을 늘리거나 잘라서 맞추는 방식이 아닙니다. BananaOS 내장 듀얼 패널 SDL이 필요합니다.

## 설치 / Install

1. 배포 ZIP을 SD 카드의 게임 데이터 파티션에 풀어 기존 `roms` 폴더와 합칩니다. GitHub 자동 생성 Source code ZIP이 아닌 테스트 배포 ZIP을 사용하세요.
2. Steam **Windows판 1.0.1o-FULL**의 정품 `Balatro.exe`를 아래 경로에 그대로 복사합니다. EXE를 풀거나 실행할 필요가 없습니다.
3. BananaOS **Ports → Balatro**를 실행합니다. 첫 실행에서 오프라인으로 설치한 뒤 게임을 시작합니다. 이후에는 빌드 캐시를 검사하고 재사용합니다.

바나나의 **포트 게임 하단 화면** 기능이 켜져 있으면, 시험 OTA 0.8.0.22는 양쪽 화면을 넘겨주는 방식으로 자동 재시도합니다. 자동 재시도가 없는 펌웨어에서는 설정 → 기타 게임기 → 보조 화면의 **포트 게임 하단 화면**을 끄고 실행하세요. 여기서 끄는 건 바나나 메뉴 오버레이이고, 발라트로 하단 화면은 사용합니다.

```text
SD:/
└── roms/ports/
    ├── Balatro.sh
    └── BalatroDual/
        ├── gamedata/Balatro.exe   ← 사용자가 복사
        ├── installer/           ← 오프라인 설치
        ├── runtime/             ← LÖVE 런타임
        ├── cache/               ← 첫 실행 시 생성
        ├── saves/               ← 세이브; 업데이트 전 폴더째 백업
        └── logs/banana.log
```

게임 내 언어 선택에서 **한국어**를 선택할 수 있도록 원본 한국어 데이터와 폰트를 유지합니다. 지원 대상 파일에는 한국어를 포함한 **15개 번역 파일**이 있습니다. 시판 언어 지원 목록과 별개이며, 모든 번역의 번역률이나 실제 화면은 검증하지 않았습니다.

**확인 범위:** 두 기종 4:3 크기, 터치 좌표, Lua 패치 지점, 번역·폰트 유지, 패키징을 확인했습니다. 정품 게임을 넣은 첫 실행과 실기에서의 화면·조작·소리는 아직 미확인입니다.

### English

Experimental port for BananaOS on ANBERNIC RG DS and RG DS Plus. Each panel uses native 4:3. Extract the release ZIP to the card's game-data partition, copy your own **Steam Windows 1.0.1o-FULL** `Balatro.exe` into `roms/ports/BalatroDual/gamedata/`, and open **Ports → Balatro**. First launch installs offline; later launches reuse the checked cache. Select Korean or another included language from the game menu. If your firmware does not automatically retry without a top-only DRM lease, turn off **Settings → Other systems → Second screen → Port game panel**. This disables the firmware overlay, not the lower Balatro display. Hardware and full-game installation have not yet been tested. Back up the entire `saves/` folder before updating.

## 0.1.0-test.5
- 기본 패드 조작에서는 자유 커서를 끕니다. 왼쪽 스틱·십자키로 선택하고 터치와 카드 드래그는 유지합니다.
- 오른쪽 스틱 커서를 원하는 경우 게임 내 Settings → Video → **아날로그 커서 (Analog cursor)** 를 켜면 됩니다. 기본값은 꺼짐입니다.
- Analog cursor is off by default. Use the left stick/D-pad to navigate. Enable **Settings → Video → Analog cursor** to restore free right-stick cursor movement. Touch and deliberate controller dragging remain supported.
- Existing users: extract over the existing port, keep `saves/` and `cache/` intact. The importer migrates verified test4 (and earlier) caches; a new game EXE is not needed if that cache is intact.
- Host regression checks only; RG DS and RG DS Plus physical confirmation is still pending.

## 0.1.0-test.2
- 한국어: 갈무리 9로 교체. 목표 크기 1.1배, 긴 문장 및 폭 제한이 있는 동적 텍스트는 폭에 맞춰 줄입니다. 다른 게임 언어는 원본 폰트를 유지합니다.
- 그래픽: CRT·블룸·그림자·텍스처 품질 등을 실행 시 강제로 되돌리던 값을 제거했습니다. 블룸은 CRT를 켜야 적용됩니다. 패널별 4:3 해상도와 동기화는 고정입니다.
- 내장 패드의 진동 호출을 바나나OS SDL에 연결했습니다. 게임의 진동 설정과 외부 패드의 기존 동작은 유지합니다.
- 기존 roms 폴더에 덮어쓰고 게임을 시작하세요. 이전 캐시가 정상이라면 설치 파일을 다시 넣지 않아도 됩니다. 세이브는 그대로입니다.

갈무리 9: [Galmuri v2.40.4](https://github.com/quiple/galmuri/releases/tag/v2.40.4), SIL OFL 1.1. 원본 폰트 파일은 수정하지 않았습니다.

## Credits & license

- [Blood_roc / Balatro for RGDSplus R4.5](https://github.com/LPF970915/Balatro-for-RGDSplus/releases/tag/r4.5), based on commit `ef1bae34c300e731a937f6744f3ae8ab7716fcc9`. **Unofficial BananaOS adaptation by SET MAN's BananaOS project**, not endorsed by Blood_roc or the original game publisher.
- [BananaOS](https://github.com/Bananalinux/BananaLinux) and [casualducko / eReaderDS](https://github.com/casualducko/eReaderDS) for the Linux dual-panel SDL approach.
- R4.5 adapter terms: [non-commercial](LICENSE.md). [Third-party licenses](THIRD_PARTY_NOTICES.md) for the PortMaster/LÖVE components remain in effect. No game, save, or original game assets included; the installer uses the user's own files.

**Package from source:** `python3 tools/build.py`. **Run host checks:** `python3 tests/verify.py` (requires liblua 5.4).
