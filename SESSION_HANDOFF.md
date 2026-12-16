# SESSION HANDOFF

## 완료: NuGet 준비 로그 간소화 (2.6.7)
- 공통 Windows 환경 준비에서 NuGet 실행 확인에 `help -Verbosity quiet`를 사용. 설치된 NuGet 6.0.0에서 `[READY]` 한 줄만 출력됨을 확인했고, 실패 중단 포함 환경 검사 95개 통과. 2.6.6→2.6.7 PATCH(로그 변경).

## 완료: VS Code Windows Debug 실행 구성 명시 (2.6.6)
- Windows Debug를 실행 구성 목록 첫 항목으로 배치하고 앱 진입점과 Debug 환경 준비를 명시. Release 실행 및 패키징 경로는 유지. 2.6.5→2.6.6 PATCH(VS Code 실행 설정 수정).

## 완료: VS Code Windows Release 빌드 후 실행 구성 (2.6.5)
- `Flutter (Windows) Release - Build and Run` 구성에서 기존 Release 빌드 작업 성공 후 번들의 EXE를 실행. `Ctrl+F5` 사용법과 Microsoft C/C++ 확장 요구사항을 README에 기록. 기본 빌드·패키징 작업은 그대로 유지. 2.6.4→2.6.5 PATCH(VS Code 실행 설정 수정).

## 완료: Flutter 실행 래퍼 제거 (2.6.4)
- `flutter.ps1`을 삭제하고 Windows·Android 릴리스 빌드가 공통 환경 준비에서 반환한 Flutter 실행 파일을 직접 사용하도록 변경. 실제 SDK 설치나 앱 빌드는 수행하지 않고 격리 테스트로 검증. 2.6.3→2.6.4 PATCH(빌드 스크립트 정리).

## 완료: 자동 커밋 메시지 한글화 규칙 (2.6.3)
- [SESSION_RULES.md](SESSION_RULES.md)에 자동 커밋의 제목과 본문을 한글로 작성하는 규칙을 추가. 2.6.2→2.6.3 PATCH(문서 규칙 변경, 앱 동작 변경 없음).

## 완료: 루트 Flutter 의존성 갱신 스크립트 (2.6.2)
- 루트 전용 [Update-FlutterDependencies.ps1](Update-FlutterDependencies.ps1)에서 outdated → upgrade → clean → get 순서를 실행하고 실패 시 중단. `third_party`는 별도 순회하지 않음.
- PowerShell 5.1·7에서 두 실행 파일 후보 처리, 실행 순서, 실패 시 중단, 호출 위치 복원을 격리 검증. 실제 의존성 갱신·빌드 정리는 실행하지 않음. 2.6.1→2.6.2 PATCH(개발용 스크립트 추가). 기존 [app.dart](lib/core/app.dart) 변경과 `flutter.ps1` 삭제는 제외.

## 완료: 항목편집 표시 설정 창 스타일 통일 (2.6.1)
- 하단 텍스트 설정과 같은 공용 창 프레임, 목록 선택 표시, 하단 버튼 배치를 적용. 닫기·취소·Esc와 저장 중 닫기 차단을 확인. 권한·표시 정책·DB 저장은 변경하지 않음.
- 두 설정 화면 관련 테스트 5개 통과, 정적 분석 오류·경고 없음. 2.6.0→2.6.1 PATCH(UI 스타일 수정). 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 항목편집 표시 설정 (2.6.0)
- 협력업체 관리자(등급 1) 이상이 13종 항목의 설정 칸별 보임·읽기 전용·숨김을 지정. 1D·2D 하단 text를 각각 포함하고, 잠긴 칸은 새 항목 기본값을 안내. 취소는 모든 미저장 변경을 폐기.
- 전체 거래처 공통 정책을 업무 SQL Server에 저장. 항목편집을 다시 열면 최신 정책을 읽으며 기존 항목의 값과 출력은 유지. 새 2D 항목은 형식이 숨겨져도 QRCode 기본값으로 저장.
- 메뉴·저장 계약·설정 화면·항목편집 관련 83개 통과(기존 회귀와 수정 후 집중 테스트 합계). 정적 분석 오류·경고 없음, SDK/스타일 안내만 확인.
- 2.5.0→2.6.0 MINOR(공통 항목편집 표시 정책 기능 추가). 배포 전 DB 관리자가 [SQL 설치 스크립트](doc/BM_LABEL_COLUMN_DISPLAY.sql)를 실행해야 함. 운영 DB 적용·설치본 생성은 하지 않았고 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 바코드 하단 텍스트 일괄 설정 (2.5.0)
- 책임자(등급 2) 이상에게 설정 메뉴를 표시. 1D와 2D를 독립적으로 개별 항목 → 라벨크기 → 브랜드 → 아이디(같은 거래처 전원) 순서로 적용. 설정 트리에서 상속 출처 확인·초기화, 항목별 미리보기를 제공.
- 업무 SQL Server에 저장하고 공용라벨·항목 편집·품목 미리보기·라벨/저울 발행에 연동. GS1은 실제 바코드 형식에 맞는 문구를 적용하고, 나트륨 QR은 하단 글자 미표시를 유지. 스캔값은 변경하지 않음.
- 권한·해석기 53개, 설정 화면·DAO 6개, 항목 편집·네이티브 GS1 6개, 공용라벨 연결 5개 통과. 정적 분석 오류 없음(기존 경고 및 SDK 안내만 확인).
- 2.4.0→2.5.0 MINOR(공유 설정 기능 추가). 운영 DB 적용·실물 출력·설치본 재생성은 하지 않음. 배포 전 DB 관리자가 [설치 스크립트](doc/BM_RICH_BARCODE_CAPTION.sql)를 실행하고, 같은 거래처의 다른 사용자에서 라벨크기 재열기 또는 품목 새로고침 후 적용을 확인해야 함. 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 나트륨 표시 사항 설정 화면 (2.4.0)
- 레거시 6행 저장 형식과 na3.php 쿼리 규칙을 확인하고, 키워드 선택·테스트 QR·미연결 저장 차단을 추가. 테스트 입력값은 저장하지 않음.
- 2.3.1→2.4.0 MINOR(나트륨 설정 UI 추가, 기존 DB 모델·스키마 유지). 관련 18개 및 네이티브 2개 통과. 생성 PNG에서 나트륨 URL 전체가 디코딩되는지 확인했으며, 운영 웹페이지·DB·실물 출력은 직접 확인하지 않음.
- 정적 분석 오류/경고 0(기존 Material info 3건). 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 2D 바코드 개체 모듈 배율 안내 (2.3.1)
- README에 고정 개체 안에서 모듈 배율에 따라 QR 크기가 비례하지 않는 이유를 기록. 인코더 요청 크기, 일반 QR의 정수 픽셀 모듈·여백, 비율 유지 리사이즈와 1→2→3 계산 예시를 설명.
- QR 배율 및 1D 높이 기존 테스트 2개 통과. README의 예시 계산 결과 84→42→63픽셀 확인.
- 2.3.0→2.3.1 PATCH(README 안내만 추가, 렌더링 동작 변경 없음). 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 2D 바코드 생성방식별 설정 정리 (2.3.0)
- 첨부 표 3장 기준으로 기본·사용자 정의·나트륨 모드 입력을 분리. 미사용 체크박스·Pixel size·Scale은 UI에서만 제거했고, 숨김 데이터·캡션/자동 증가 설정은 해당 출력 경로에서 제외. DB 값과 스키마는 유지.
- 정렬을 한글로 표시하고, 글꼴 선택·텍스트 크기를 새 2D 개체에 적용. 개체 속성에서 지정한 정렬은 저장/재로드 및 품목 미리보기·발행 데이터에 유지. 2.2.0→2.3.0 MINOR(2D 개체 정렬과 텍스트 초기값 기능 추가).
- 항목 편집 6개, 해석·출력 46개, 네이티브 8개 통과. 제거한 세 필드만 다른 동일 QR 테스트 라벨에서 PNG 바이트와 디코딩값이 같음을 확인. 운영 D라벨 원본·실물 출력은 직접 비교하지 않았고 검증 범위를 README에 명시.
- 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외. 설치본 재생성은 하지 않음.

## 완료: 1D 바코드 항목의 독립 하단 text (2.2.0)
- 첨부 이미지 확인. `사용자 정의 text` 아래에 `하단 text`와 키워드 버튼을 추가. 문구는 스캔값을 바꾸지 않고, 공란은 기존 표시값을 사용함. `번호 표시`를 끄면 문구를 보존하면서 입력·버튼을 비활성화함.
- 2.1.2→2.2.0 MINOR(독립 문구 편집 기능 추가). 기존 캡션 저장 필드를 사용해 DB 스키마와 기존 스캔값 유지.
- 해석기·항목 편집 91개와 네이티브 바코드 관련 6개 통과. 키워드 치환, 독립 스캔값, 설정 저장과 재활성화, 기존 QR 및 바코드 그림·스캔값 검증. 분석 오류/경고 0(기존 Material info 3).
- 운영 DB 접속·설치본 재생성은 하지 않음. 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 연결 바코드 삽입의 텍스트 표시 설정 (2.1.2)
- 첨부 이미지 확인. 연결 시 1D `번호 표시`·2D `하단 text 표시`를 체크 초기값으로만 사용하고, 삽입 시 사용자가 선택한 표시 여부를 개체에 저장. 2D 삽입 창에도 표시 체크박스, 글꼴·크기 입력을 표시.
- 1D 끄기·2D 켜기와 2D 글꼴/크기의 렌더 요청 및 저장·재로드, 기존 연결 초기값과 QR 출력·GS1·개체 크기 동작을 검증. 네이티브 포함 관련 13개 통과, 분석 오류/신규 경고 0(기존 canvas 경고 10·SDK info 3).
- 2.1.1→2.1.2 PATCH(삽입 UI 조정, 기존 저장 설정 사용). 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외. 설치본 재생성은 하지 않음.

## 완료: 사용자 정의 창 미리보기 품목 목록 높이 제한 (2.1.1)
- 첨부 이미지 2장 확인. 선택란 아래부터 실제 창 하단까지 목록의 최대 높이를 제한하고, 남은 품목은 목록 안에서 스크롤하도록 수정. 2.1.0→2.1.1 PATCH(미리보기 목록 UI만 변경).
- 900×600·1400×900에서 수정 전 목록이 화면 상단까지 넘어가는 실패를 재현. 수정 후 두 크기에서 40개 품목의 목록 경계와 마지막 품목 스크롤·선택·미리보기를 확인. 관련 8개 테스트 통과, 분석 오류/경고 0(기존 Material info 2).
- 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외. 설치본 재생성은 하지 않음.

## 완료: 2D 바코드 문구·정렬·위치·간격 (2.1.0)
- 1.9.2 이미지·로그와 레거시 QR 생성 경로를 대조. 품목 미리보기에서 치환된 문구가 개체 메타데이터에 전달되지 않고 렌더러가 항상 가운데에 그림.
- 항목 편집의 문구/정렬을 품목 미리보기에 적용하고, QR 개체에서 위·아래 위치와 간격을 저장하도록 구현. 2.0.3→2.1.0 MINOR(새 개체 속성 2개, 기존 개체의 기본값은 아래·간격 0).
- 항목 편집 57개, 해석기 31개, 네이티브 포함 바코드 7개 통과. 실제 PNG에서 오른쪽 캡션과 위/아래 위치·간격을 검사하고 스캔값 `1234`가 유지됨을 확인. 개체 이동·크기 변경·워크북 저장/재로드 후 위치와 간격 보존을 검증.
- 분석 오류/신규 경고 0(기존 canvas 경고 10·SDK info 8). 운영 DB·실물 출력·설치본 재생성은 하지 않았고 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 1D 바코드 항목 편집의 비율 입력 제거 (2.0.3)
- 1.9.2 로그에서 1D 비율 10→20 저장을 확인. 1D 항목 편집의 `비율 조절`·`비율`을 제거하고, 글자 크기는 기존 개체 속성의 `텍스트 크기`로 조정하도록 안내.
- 2.0.2→2.0.3 PATCH(국소 UI 변경, 저장/DB 호환 유지). `번호 표시` 변경 시 기존 비율 저장값을 덮어쓰지 않고 2D 표시/글꼴 설정을 유지하는 회귀 포함 항목 편집 57개, 기존 개체 글꼴·저장/재로드 2개 통과. 변경 Dart 분석 오류/경고 0(기존 Material info 2).
- 운영 DB 접속·실물 출력·설치본 재생성은 하지 않음. 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 2D 바코드 삽입의 하단 text 표시 검증 (2.0.2)
- 1.9.2 로그에서 2D 항목의 `showQRCodeText`만 1→0으로 저장되고 `showBarcodeNum`은 1로 유지된 것을 확인. 이미지의 하단 `ITEM`은 이전 버전에서 1D 번호 표시 플래그를 읽은 결과.
- 실제 수정은 2.0.1의 연결 기본값 수정에 포함됨. 1D 번호 표시 플래그를 반대로 설정한 두 경우에 #2DBARCODE 선택→삽입→렌더 요청·개체 메타데이터·네이티브 PNG 하단 잉크를 검사하고, 두 PNG에서 같은 `ITEM`이 디코딩되는지 검증하는 회귀 추가.
- 네이티브 포함 관련 5개 통과, 변경 테스트 Dart 분석 오류/경고 0(기존 Material info 1). 2.0.1→2.0.2 PATCH(회귀 테스트·사용자 안내만 추가, 실행 동작/DB/API 변경 없음). 운영 DB·실물 출력·설치본 재생성은 하지 않음. 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 바코드 속성 연결 ID 변경 시 이미지 재생성 (2.0.1)
- 1.9.2 로그·이미지 2장 확인. 직접 삽입은 QR이지만 속성의 연결 정보만 저장한 개체는 같은 값도 CODE128로 출력됨.
- 기존 속성 편집에서 연결을 선택해도 `code128`로 남는 회귀 실패를 확인. 삽입과 샘플 데이터 선택을 공유하고, 연결과 해제 모두 적용 시 렌더링하도록 수정함. QR의 자체 텍스트 표시 설정, 수동 형식 변경 및 해제 후 유지, 기존 위치/크기/회전/스타일 보존을 검증함.
- 2.0.0→2.0.1 PATCH(연결 편집의 국소 동작 수정, 기존 저장 파일 자동 변환 없음).
- 연결·해제·삽입·품목 미리보기 focused 14개, 네이티브 생성/디코딩 3개 통과. 직접 삽입과 속성에서 연결한 QR이 품목별 실제 값을 동일하게 스캔하며 명시적으로 바꾼 CODE128 형식도 유지함. 정적 분석 오류/신규 경고 0(기존 canvas 미사용 경고 10·SDK info 6).
- 속성 렌더링 실패·치수·비동기 관련 14개 추가 실행도 통과(일부 중복). 운영 DB·실물 출력·설치본 재패키징은 하지 않았고 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 1D 바코드 사용자 정의 text를 스캔값으로 사용 (2.0.0)
- 1.9.2 이미지·로그 확인. `BARCODE` 원본과 별도로 `#TEST` 치환값을 하단에 표시하고 있어 원본이 없는 품목에서는 바코드가 생성되지 않음. 레거시 텍스트 연동의 키워드 치환 후 인코딩 경로를 대조함.
- 로그의 해당 바코드는 기본 방식 CODE128이고 `barcodeText`만 `#TEST`로 저장됨. 기존 resolver에서 원본 유무·템플릿 공백 관련 회귀 4개 실패 확인 후, 공통 resolver가 사용자 정의 조합을 스캔값과 하단 글자로 사용하도록 수정함. 설정 없는 일반 바코드, QR 및 GS1의 기존 동작 유지.
- 1.9.3→2.0.0 MAJOR(기존에 하단 글자만 바꾸던 사용자 정의 text가 스캐너에 전달하는 값까지 바꾸는 실행 계약 변경). 저장 포맷·DB 스키마는 변경하지 않음.
- 관련 바코드·QR·GS1 77개, 최종 resolver 전체 31개, 네이티브 인코더 2개 통과(실제 120×60 Code 128 PNG를 디코딩해 원본 `123`/공백 모두 `1238`, 품목 전환 후 `11` 확인). 키워드 편집 미리보기, 빈 조합 오류, EAN 형식/체크디지트, 원본 및 템플릿 불변도 검증. 변경 Dart 정적 분석 오류/경고 0(기존 Material info 3).
- 운영 DB 접속·실물 출력·설치본 재패키징은 하지 않음. 다음 사용자 확인: 대상 품목 2개의 미리보기와 실물 스캔값이 동일한 `#TEST` 결과인지 확인하고, 기존 하단 글자 전용 설정을 사용하던 스캐너 연동의 값이 의도에 맞는지 점검. 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.

## 완료: 공용 라벨 불러오기 메뉴 활성 조건 (1.9.3)
- 1.9.2 제출 로그와 이미지 확인. 새 라벨의 빈 시트에서 불러오기 창이 열렸으나, 이후 셀 선택으로 저장 버튼이 활성화되면 메뉴가 비활성화됨.
- 저장 버튼 상태와 분리하여 키워드·저장된 양식·편집 중인 시트 내용으로 메뉴 및 명령 실행을 판단. 실제 저장 중과 기존 품목·권한 검사는 유지.
- 셀 클릭으로 저장 버튼이 활성화된 빈 시트에서 명령 실행, 키워드만 존재·저장된 양식만 존재·미저장 시트 내용이 있는 경우의 차단을 검증. 관련 39개 통과, 운영 DB용 테스트 1개 제외. 변경 Dart 정적 분석 오류/경고 0(기존 Material info 4). 운영 DB 접속·설치본 재패키징은 하지 않음.
- 1.9.2→1.9.3 PATCH(메뉴 활성 조건 수정, 저장/DB/API 호환 유지). 기존 [app.dart](lib/core/app.dart) 사용자 변경은 제외.
- 제출 로그의 신규 대상은 날짜·시간 사용 플래그가 기본값 1로 조회됨. 기존 복사 SQL은 이 값도 대상 설정으로 판단하므로 메뉴와 별개로 실제 복사를 차단할 수 있음. 이번 메뉴 수정에서 DB 덮어쓰기 방지 조건은 변경하지 않음.

## 완료: Windows 한국어 추가 글꼴 설치 전제조건 (1.9.2)
- 사용자 승인: 굴림을 다른 글꼴로 바꾸거나 파일을 재배포하지 않고, 설치 시 확인하여 없을 때만 동의/UAC 후 Windows 공식 한국어 추가 글꼴 설치.
- ISS에 앱과 동일한 Windows Fonts의 gulim.ttc 존재/비어 있지 않음 검사, native DISM의 Language.Fonts.Kore 기능 설치 및 재확인 추가 완료. 기존 ODBC 오프라인 MSI 흐름과 사용자별 비승격 앱 설치는 유지. 글꼴 누락 시 Windows Update/회사 정책·인터넷 필요 가능성을 사전 고지.
- 취소/실패/설치 후 글꼴 미확인/무인 설치 누락은 차단하고 로그·수동 설치 안내, 재부팅 필요 시 앱 자동실행 차단을 공통 처리. Inno7 native 경로 변환/6 Sysnative 접근 및 WOW64 상태 복원 처리.
- 최종 PS7/5.1 각각59개 배포 검사 및 production Pascal의 글꼴 누락/빈파일/설치 후 미반영/취소/실패/로그폴더 실패/3010/1641·ODBC 조합 분기 모두 통과. Inno7.1.1 실제 컴파일 및 native cmd의 AMD64 실행도 확인(승격/시스템 변경 없음). Inno6 전용 분기는 API 기준 반영했으나 실제6 컴파일러 검증은 하지 않음.
- 실제 Windows x64 Release build 성공·EXE FileVersion/ProductVersion1.9.2·CRT/bundle 검증, 실제 Inno 패키징 및 ZIP 내 단일EXE/크기/바이트 일치·SHA256 재확인. `installer\Setup_LabelManager_v1.9.2.exe`·ZIP·SHA256 생성. ZIP SHA256: `6C7AD0F21395F403B1DC94108E34C67B68191B8B61AF1CCF47748BF825EA1119`.
- 1.9.1→1.9.2 PATCH(설치 전제조건 보완, 앱 출력/DB/API/기존 글꼴 불변). 관련5파일 분리 커밋 완료: `5b728cc3`·push 없음. 기존 app.dart/lock4개 변경 보존·제외. 후속 handoff 해시기록은 버전 재증가 없음.
- 다음 사용자 확인: 글꼴 없는 일반 Windows에서1.9.2 설치→글꼴 동의/UAC→Windows Update/정책에 따른 기능 설치→굴림 재확인→앱 로그인/GoDEX 출력. 글꼴이 있으면 설치/교체 없이 통과해야 함. 실제 클린PC의 승격·Windows 기능 설치/ARM64 기기/프린터 출력은 별도 검증 필요.
- 공유 개발 PC의 실제 글꼴/ODBC 설치·제거, Windows Update 정책 변경, 운영 DB 접속·실물 출력은 하지 않음.

## 완료: 설치 대상 PC의 ODBC 누락 보완 (1.9.1)
- 제출 이미지의 앱 버전은1.8.22·서버 접속 실패 일반 메시지만 표시되어 실제 원인은 로그 없이 확정할 수 없음. 현재 ISS에는 ODBC 검사·설치가 없고 앱은 x64 ODBC Driver18 우선/IM002일 때17 fallback을 사용함.
- 사용자 확정: 앱의 사용자별 비승격 설치 유지, ODBC가 없을 때만 별도 관리자 승인(UAC), Microsoft 설치 파일을 설치 프로그램에 동봉하여 대상 PC 다운로드 없이 설치.
- Microsoft 공식 한국어 ODBC18.7.1.1 x64/ARM64 MSI를 다운로드해 Microsoft 서명·버전·아키텍처 확인.18.7부터 VC재배포 사전설치 불필요(공식문서). 고정SHA256 다운로드/캐시 검증 및 동봉, 64비트등록·DLL 확인, 별도runas MSI full UI(사용자 라이선스동의), 취소/실패/등록누락 차단·재부팅시 앱자동실행 차단 구현. 앱 DB 연결 코드는 불변.
- 1.9.0→1.9.1 PATCH(설치 누락 전제조건 보완·기존 앱/DB/API 호환). PowerShell7/5.1 각각 격리 패키징·실제ISCC·production Pascal 부작용모의 실행59검사 최종 통과. 실제64비트등록 계약·18/17 재사용·손상18·x64/ARM64·해시불일치·UAC/마법사 취소·설치후등록누락·3010/1641·무인설치 차단을 검사. PS5.1의 native 오류 출력은 ToString으로 수집하여 임의 줄바꿈에 의한 assertion 실패 제거.
- 실제 Windows x64 Release build 성공·EXE FileVersion/ProductVersion1.9.1 확인, 공식CRT 수집·bundle검증 및 version.txt 갱신. flutter_zxing C++ 경고는 있으나 빌드 성공. 실제 Inno7.1.1 패키징 성공: `installer\Setup_LabelManager_v1.9.1.exe`·ZIP·SHA256 생성. ZIP 내 단일EXE/크기·체크섬 재확인.
- ZIP SHA256: `8C0737F4A6723FD0F8D17384EF3AE5B9BE5CB8152625C842B7F9DE4078A18594`. MSI 캐시는 다음 오프라인 패키징용으로 보존. 개발 PC의 시스템 드라이버 설치·제거/운영DB 접속은 하지 않음. 기존 app.dart/lock4개 변경 보존·제외. 관련7파일 분리커밋 완료: `21e9533b`·push 없음. 후속 handoff 해시기록은 버전 재증가 없음.
- 다음 사용자 확인: 일반 사용자 PC에서1.9.1 설치→ODBC 미설치 시 별도 관리자 승인/Microsoft 사용조건 동의·설치 완료→앱 로그인/접속 확인. 실제 클린PC의 UAC·ODBC 설치/ARM64 기기/네트워크·서버 연결은 이 개발 환경에서 직접 검증하지 않았음. 드라이버 준비 후에도 실패하면 SQLSTATE가 있는 앱 로그로 별도 원인 확인 필요.

## 완료: G500 드라이버 전용 설정 화면 (1.9.0)
- 사용자 이미지2장 확인. 라벨출력 프린터 설정에서 G500의 페이지 설정(노출된 라이너 너비/방향/효과), 디더링, 용지·옵션 전체를 별도 앱 UI로 제어하고 향후 일부 기종 확장 요청.
- 기존 속성 버튼은 DocumentProperties 대화상자 결과를 SetPrinter level9(현재 Windows 사용자 기본값)에 저장. 새 G500 경로는 앱 전용으로 분리하고 기존 앱의 용지 크기/방향/매수 우선순위를 유지함.
- 설치된 FILE: 검증 큐의 Godex G500/Seagull12.8 PrintCapabilities·PrintTicket을 읽기 전용 확인. 방향/뒤집기/음화/디더링, 용지 설정, 속도4종(50.8~127mm/s), 어두움0~19 및 조건부 활성화/숫자 범위를 제공함. 노출된 라이너 좌우 너비는 확인한 공개 capability 필드에 없음. 비공개 DEVMODE 바이트 추정/레지스트리 직접수정은 하지 않음.
- 사용자 확정: 라이너는 네이티브 편집창 연결 허용, 설정은 앱 전용 저장, 기존 출력 방향 우선. 네이티브 편집도 작업용 DEVMODE만 반환하고 SetPrinter를 호출하지 않음.
- PrintTicket capability/현재값 기반 자체4탭UI·조건부활성화·숫자검증, 프린터 큐별 opaque DEVMODE/driver버전 저장, 상위 적용 전 취소시 폐기, 실제 Windows 출력옵션 전달 구현. 공용라벨 출력창도 동일UI 연결. 드라이버변경/손상/거부는 오류 표시·명시적 기본값 재로드.
- 실제 Seagull12.8은 속도/어두움의 기종별 필드보다 공통값(Ptxcn_*)을 우선함을 확인. 매 변경 시 공통값 일치 및 어두움 정수percent 올림 변환으로 속도4×어두움20=80조합의 실제 읽기값 일치 검증. 생성 PRN ^S5/^H19, 용지 간격4.25/전방1.25/정지-1.00mm 및 Windows기본값불변/구버전거부 확인. 기존4조건 네이티브 배경/흰글자 검사 통과.
- 실제 네이티브 XML은 들여쓰기 공백이 있어 Value leaf를 trim하여 종류/현재값/표시명을 해석하도록 검증. 실제20개 필드의4탭UI, 방향연동복원, 값거부/취소/저장 및 출력/설정/기본설정/dispatcher/persistence 관련6파일 최종53/53 통과. 모든 경로의 공용라벨 창 닫기에서 미적용 draft 폐기 보강 후 기존 출력창8/8 재통과(관련 총61개). 변경7Dart analyze 오류/경고0·SDK Material계열info4. 최종 Windows Debug build/exe FileVersion·ProductVersion1.9.0 확인.
- 실제 네이티브 라이너 편집 UI 조작/실물 품질은 사용자 확인 필요. 네이티브창의 공용 용지서식 추가·수정·삭제는 드라이버 자체에서 시스템에 반영할 수 있어 README에 주의 명시. 운영DB 접근/실물인쇄 없음.
- 1.8.48→1.9.0 MINOR(새 기종별 설정·저장·네이티브 출력 연동, 기존 저장/API 호환). xml 직접 의존성 추가. 기존 app.dart/lock4개 변경 보존·관련 xml lock 분류만 분리. 관련18파일 분리커밋 완료: `3fa34137`·push 없음. 후속 handoff 해시기록은 버전 재증가 없음.

## 완료: 라벨출력 줄간격 조정 원리 문서화 (1.8.48)
- 요청은 README 설명 보강만이며 앱 동작 코드는 변경하지 않음. 출력용 텍스트 배치 함수와 기존 줄간격/여백 테스트를 대조함.
- README 자동줄간격 절에 설정 안 함/배율 비교표, 셀 내부 여러 줄과 자동 줄바꿈, 100%와 미설정의 차이, 표115%·고정 높이, 여백에 의한 미설정 문단 높이 증가 예외, 후속 문단/개체 이동 및 원본 보존을 정리함.
- 1.8.47→1.8.48 PATCH(문서 보강·실행 경로/저장/DB/API 변경 없음). 기존 줄간격/여백2파일15/15 통과·문서 공백 검사 통과. README/pubspec/handoff만 분리커밋 완료: `a79792f0`·push 없음. 기존 app.dart/lock4개 보존·제외. 후속 handoff 해시기록은 버전 재증가 없음.
- 문서 전용 요청으로 Windows 재빌드/운영DB 접근/실물인쇄는 하지 않음. 기존 Debug 실행 파일은1.8.47이며1.8.48은 다음 빌드 시 반영.

## 완료: 줄간격 170%에서 왼쪽 여백 변경 시 상단 이동 (1.8.47)
- 제출 이미지2장 및 로그(v1.8.22) 확인. 80×60, 줄간격170, 왼쪽여백0→10mm에서 첫줄이 내려가는 현상. 여백에 따른 정상 줄바꿈/후속 문단 이동은 유지하면서 불필요한 첫줄 세로이동만 제거.
- 공통 출력용 row 높이 계산·native/캡처 TextSpan은 cell lineHeight를 사용하지만 화면 painter의 기본 TextStyle은 이를 누락함. 실제170%/왼쪽0→10→0/150%zoom 회귀가 수정 전 첫파란글자 y74→84(10px 하강)로 실패하여 재현 확인.
- 일반 텍스트의 가운데 정렬 잔여높이가 줄바꿈 수에 따라 증가하는 것이 원인. 기존 inline/캡처와 같은 유효 lineHeight를 화면의 일반·inline TextSpan 기본 style에도 반영하는 최소수정. 세로쓰기/별도 script painter 등은 변경하지 않음. 원본 여백/row 높이/폰트·기존 줄바꿈 로직 불변.
- 80/170/300% × 왼쪽0→10→0mm/150%zoom 실제 픽셀 focused3/3 통과. 미리보기/원본 캡처/Windows native 또는 fallback의 첫줄 상단 유지·원본불변 확인. 최종 여백 전체9/9 및 변경2Dart analyze 오류/경고0(기존Material info2) 재통과.
- 1.8.46→1.8.47 PATCH(화면의 줄간격 렌더 누락만 수정·저장/DB/API 호환), README 반영.
- 관련5파일813통과/1실패(typed object culling includes exact clip boundary contact). 수정 전 painter에서도 동일 expected>20/actual0 실패 확인하여 본수정과 무관한 기존이슈로 유지. 본 TextSpan 수정 복원 후 최종9/9 재통과. Windows Debug build 성공·exe FileVersion/ProductVersion1.8.47 확인.
- 관련5파일 분리커밋 완료: `4a34d51b`·push 없음. 후속 handoff 해시기록은 버전 재증가 없음. 사용자 확인: 80×60 품목/줄간격170에서 왼쪽여백0→10→0으로 변경해 첫줄 상단 유지 확인. 정상 줄바꿈/후속 문단 이동은 유지. 운영DB 접근/변경·실물인쇄 미실행.
- 기존 app.dart/lock4개 보존·제외. 운영DB 접근/변경·실물인쇄 없이 재현. 다음 PATCH 1.8.47.

## 완료: 공용라벨 출력 시스템 통일화 (1.8.46)
- 제출 이미지의 Flutter 라벨출력 배치에 공용라벨 출력창을 맞춤: 여백(왼쪽/오른쪽/위쪽), 출력 조정(왼쪽 밀기/위쪽 밀기/추가 영역/가로 폭 보정), 자동줄간격/출력방향, 프린터 선택 순서. 공용라벨 매수/발행/적용/취소는 유지.
- 기존 공통 LabelPrintSettingsPanel의 조정용 controller 3개를 workbench가 전달하지 않음. preferences/model/raster는 이미 해당 필드를 지원하지만 공용라벨의 로드/저장/실제 옵션 생성이 누락됨. shared panel 현대식 배치 및 매수/버튼 충돌 해소, 실제 옵션/저장 연결 완료.
- 레거시 PrintSetupInfoCommDlg.cpp의 오른쪽 여백/밀기 로드·적용·printData 전달과 제출 이미지를 대조함. 기존 app.dart/lock4개 보존·제외, 운영DB/실물인쇄 없음.
- focused10/10: 창 배치/독립버튼/매수/퍼센트·수명주기/포커스, 불러오기→수정→실제 current 옵션→Windows BGRA 픽셀의 이동/오른쪽 잘림→적용→재열기 및 잘못된 입력 차단. 공유 PDF 단일파일 false 유지 확인.
- 공통 snapshot parser로 Apply/Issue 입력 검증, 실제 렌더 전에 여백 오류 안내. 신규 입력 helper는 NaN/무한대/잘못된 문자열/음수 오른쪽 여백을 명시적으로 거부. 변경5Dart analyze 오류/신규경고0, 기존 unused2(HEAD에도 존재)·Material info3 유지.
- 관련 출력/설정/prefs/session/밀기미리보기/줄간격6파일 전체77/77 통과. focused10과 중복2를 제외해 고유85개 통과. Windows Debug build 성공·exe FileVersion/ProductVersion1.8.46 확인.
- 1.8.45→1.8.46 PATCH(기존 출력창/출력 옵션 국소 통일·DB/저장/API 호환), README 반영.
- 관련8파일 분리커밋 완료: `d4fcd30e`·push 없음. 후속 handoff 해시기록은 버전 재증가 없음. 다음 사용자 확인: 공용라벨 저장 옆 출력→오른쪽 여백/밀기 입력→적용·재열기→실물 발행. 운영DB변경/실물인쇄 미실행.

## 완료: GS1 사람이 읽는 텍스트의 AI 괄호 표시 (1.8.45)
- 요청: 하단 `0108809357930266`을 `(01)08809357930266`로 표시. 인코딩 원문/FNC1/스캔 데이터는 변경하지 않음.
- 원인: resolver의 GS1 표시 문구가 원문이며, 품목/출력 metadata에서도 GS1 표시 문구를 제거함. 정확한 AI 경계를 아는 resolver에서 `(실제AI)값`을 별도로 조합하고 공통 metadata 경로에 전달 완료. 인코더/스캔 데이터 변경 없음.
- 개체의 사람이 읽는 텍스트 checkbox/앞뒤 텍스트는 보존. AI 키워드의 셀용 GS1 code 표시 옵션과 하단 caption은 독립. 복수 AI/가변길이 FNC1/3102/GTIN 및 표시·미표시/3형식 회귀 통과.
- focused GS1 15개 통과·native 조건2개 skip. 관련4파일 전체 native 실행350통과/2실패: 한글 ANSI RTF의 딸기→딪기 기대값 불일치, 패널재생성 확대율110→200. 수정 전 resolver로 두실패만 재실행하여 동일실패 확인·본수정과 무관, 기존이슈는 범위외로 유지. resolver 수정 복원 완료.
- 괄호 caption 포함 실제 PNG 3AIM/원문/FNC1/120px geometry 및 GTIN/SSCC 표시·미표시·앞뒤 텍스트 검증 통과. 변경4Dart analyze 오류/경고0·기존Material info2. 최종 native GS1 focused23/23 통과. Windows Debug build 성공·exe FileVersion/ProductVersion1.8.45 검증.
- 1.8.44→1.8.45 PATCH(하단 표시만 수정·저장/DB/API 호환 유지), README 반영. 기존 app.dart/lock4개 보존·제외. 운영DB변경/실물인쇄 없음.
- 관련7파일 분리커밋 완료: `3bf7e463`·push 없음. 후속 handoff 해시기록은 버전 재증가 없음. 다음 사용자 확인: GS1 연결 개체의 사람이 읽는 텍스트 표시→저장→품목 GTIN 입력→하단 `(01)08809357930266` 및 실물 스캔/인쇄 확인. 운영DB저장/실물스캐너 앱·인쇄는 미실행.

## 완료: GS1/2D 사용자 정의 키워드 편집 UI (1.8.44)
- 제출 이미지: 바코드 사용자 정의 TEXT의 키워드 표/큰 입력창/품목 미리보기 UI를 QR 사용자 정의 data 및 GS1 포함 AI 입력에도 적용 요청.
- 기존 TEXT editor 재사용 완료: QR 사용자 정의 생성방식에만 새입력UI·기존data/checkbox/다른생성방식 유지. GS1은 AI만목록표시·연속# 및 복수ID 저장/순서 유지. QR/GS1은 원래 없던200자제한 추가하지 않음.
- 미리보기는 QR 실제payload/별도QRtext, GS1 기존정규화·AI정의 및 isGs1 인코딩전달 사용. 잘못된AI 입력은 명시적미리보기오류, 기존바코드caption-only 유지. 새QR2 + GS1기존회귀2 수정하여 focused4/4, 기존caption/editor3/3 통과. 변경2Dart analyze 오류/경고0·기존Material info2.
- 1.8.43→1.8.44 PATCH(국소UI 변경·DB/저장/API 호환 유지), README 변경된 두편집UI/취소/저장/제한 설명 갱신. editor/save/resolver 전체109/109 및 native GS1 PNG/기존형식/삽입·속성6/6 통과. Windowsbuild 검증 중.
- app.dart/lock4개 보존·제외, 운영DB변경/인쇄 없음.
- Windows Debug build 성공, exe ProductVersion/FileVersion1.8.44 확인. 관련115개 통과·변경Dart 오류/경고0(기존Material info2)·공백검사 통과. **관련5파일 분리커밋 완료: `b6abb7de`**, push 없음. app.dart/기존lock4개만 dirty 유지·제외. 후속handoff 해시기록은 버전 재증가 없음.
- 다음 사용자 확인: QR 생성방식 사용자정의/GS1 포함AI 우측추가버튼→더블클릭/드래그·품목미리보기→편집창적용→속성적용→저장·재열기. 운영DB저장/실물스캐너·인쇄 확인은 미실행.

## 완료: 공용 라벨 불러오기 (1.8.43)
- 제출1.8.22 메뉴는 표시되지만 labelSheetSettings에 load-common-label command handler가 없음.
- 레거시 CommonCopyDlg.cpp 확인: 현재 거래처 브랜드/사이즈 선택, 대상 키워드/품목 존재 시 차단, 양식+키워드 신규삽입. 사용자 확정: 같은 거래처 전체브랜드 원본 허용·품목있는대상 차단. 대상 이름/소속 유지, 크기/양식/설정/키워드·보조설정/GS1 관계 신규ID로 복사.
- 기존 관리자복사 필드목록 재사용 + 전용 원자적 transaction/소유권·빈대상·동시변경 잠금 검증 구현. OUTPUT INSERTED로 명시적ID map, 양식/설정/키워드38필드·필수/최소설정(특수항목포함)/GS1 info+관계 신규ID로 복사. UI 미저장시트/품목·저장중 차단, 완료 후 전체 세션 reload. commit결과불명 재시도 차단·완료후reload오류 별도표시.
- focused import10+관리자복사6 =16/16 통과. analyzer 첫warning1/신규lint4 수정. 실제schema SHOWPLAN 컴파일전용1/1 통과(SELECT probe로 실행계획상태검증 후 직접SQL 제출·OFF finally/후속SELECT1 성공). 준비문 제출은 SHOWPLAN 결과가0행이므로 테스트만 상수ID직접제출로 변경; production파라미터계약 변경없음.
- source/target 날짜옵션 미사용 상태여도 사용자문자열·서식이 있으면 빈대상으로 보지 않음. sys.defaults 읽기전용확인: 날짜타입기본0/문자열기본NULL. GS1 relation 두ID만존재·view는 GS1_NEED_FNC1순 집계확인, AI설정+새ID관계 보존. SQL 실제실행/운영데이터복사/DDL/실물인쇄 없음.
- 1.8.42→1.8.43 PATCH(기존 미구현메뉴의 국소동작 구현·저장/DB/API 호환 유지). README 사용방법/차단조건/ID복사/검증한계 반영.
- import/manage/column-save/sheet-save-content/admin-copy/transaction **84/84(native compile1포함)** 통과, 기존 우클릭menu UI2/2 통과. 변경9Dart analyze 오류/경고0, Material deprecated info7만 존재(기존SDK/앱패턴 유지·자동fix/material_ui 전환 없음). git diff --check 통과.
- Windows Debug build/최종재빌드 성공, exe ProductVersion/FileVersion1.8.43 확인. 최종원본이름 정식String타입 유지 후 import11/11(native에서 원본목록SQL+복사SQL 모두SHOWPLAN검증) 및 변경2Dart analyze/공백검사 재통과. 총관련86개 통과(중복재실행 별도집계 안함). **관련12파일 분리커밋 완료: `fc23bff8`**, push 없음. app.dart/기존lock4개만 dirty 유지·제외. 후속handoff 해시기록 커밋은 버전 재증가 없음.
- 실제 사용자 복사/로그인·발행/실물인쇄 미실행. 다음: 비어있는대상→우클릭 불러오기→같은거래처 원본선택→복사→양식/사용항목/GS1 속성 확인; 기존대상은 차단 확인.
- app.dart/lock4개는 보존·제외.

## 완료: ODBC 결과 읽기 HY009 오류 (1.8.42)
- 최신1.8.41 로그의 DB 연결은130/174ms 성공, 이후 readOdbcCell 길이조회에서 HY009 발생. 현재TCP도24ms 성공. 서버접속 장애가 아니라 NULL TargetValuePtr/BufferLength0 probe의 Driver Manager 오류.
- 사용자 승인: 앱 동작 보존하며 수정. NULL/빈셀 fast path·한글/긴값/바이너리·형변환/연결상태 보존, native 읽기전용 상수 SELECT로 재현/수정 검증 예정. 운영 테이블 조회·변경/인쇄 없음.
- 기존 app.dart/lock4개는 제외. 수정 전 신규 non-null 회귀 및 실제 Driver18 상수 SELECT가 동일 HY009로 실패 확인.
- 작은 non-null/길이0 방식은 실드라이버 숫자형 변환에서22003으로 실패 확인하여 제거. 최종128byte 유효버퍼로 첫값을 읽고 길이초과/SQL_NO_TOTAL이면 청크를 이어읽음. 첫청크/서로게이트/바이너리원문 보존, 늦은 오류도 실패 전파. SQL_NUMERIC/BIT 형변환 및 연결상태 코드 변경 없음.
- 기본회귀6개와 native Driver18 상수SELECT1개 **7/7 통과**. native에서 NULL/빈문자·빈바이너리/한글/12000자긴문자/12000byte긴바이너리/정수·decimal·BIT 및 후속SELECT1 성공. 1392000빈셀 mock에서 읽기1392000·대형버퍼읽기0·620ms(실서버 성능 아님).
- 관련6파일 ODBC/연결상태/파라미터/DbClient/트랜잭션/시작연결 **52/52 통과(native1포함)**. 변경3Dart analyze 신규lint3개 수정 후 No issues found. git diff --check 통과. Windows Debug build 성공, exe ProductVersion1.8.42 확인.
- 새exe 실제시작 smoke: 11:57:12 시작→DB 연결75ms 성공, 창 생성/18초 유지 동안 HY009·22003·DbIsolate error 없음. 로그인/발행/업무데이터조회 없이 시작만 검증하고 생성PID8300을 정상종료. 운영데이터변경 없음.
- 최종focused native7/7 재통과. 1.8.41→1.8.42 PATCH(국소ODBC read/DB반환계약 유지), README 반영. **관련6파일 분리커밋 완료: `1cd9c2c1`**, push 없음. 기존 app.dart/lock4개만 dirty 유지·제외. 후속handoff 해시기록 커밋은 버전 재증가 없음.
- 다음 사용자 확인: v1.8.42 새exe 재실행→로그인 및 일반 조회/발행 흐름 확인. 시작연결/실제ODBC 데이터타입/연결후속조회는 검증했으나 사용자 계정 로그인·업무흐름 전체/실물발행은 미실행.

## 완료: GS1 AI 복수 키워드 선택 (1.8.41)
- 사용자 material_ui 전환을 직접 하지 않았다고 확인. 09:53경 변경 발생, 이 세션에 전환 실행 기록 없음·변경 주체 미확인. 사용자 승인으로 전환만 선별복구 및 GS1 재개. 121파일 import 치환(5파일 show한정 포함)/중복 main import·zoom 오변환·manifest 의존성 제거. root/fortune offline pub get으로 material_ui 및 불필요 전환 의존성 제거, 기존 app.dart/lock4개 변경 및 GS1 작업 보존. 전환흔적 코드/manifest/lock 없음 확인.
- 제출1.8.22 이미지/로그 확인. 포함목록의 `|` 전용 분리로 #GS1AI1#GS1AI2를 하나로 해석함. 사용자 승인 범위: GS1 복수 선택 UI + 연속#키워드 입력 지원, 2D 사용자정의 UI 제외.
- GS1 AI 체크목록 복수선택(선택순서 유지·취소 시 불변), controller 동기화 필드, shared 연속#키워드 분리 추가. 기존 목록ID/신규키워드 저장 계약 유지. 운영DB/실물인쇄 미실행.
- 기존 단일키워드1/1·새 회귀3/3 통과(복수선택/취소/AI만표시/연속입력/중복·대소문자/저장ID순서/SQL XML/가변AI FNC1조합/없는키워드 오류). 최초 새 회귀의 실패는 fixture AI정의 미제공·DB dataFormat prefix 누락으로 수정. 변경2Dart analyze 오류·경고 없음, 기존 material import info2.
- 신규블록만 포맷 후 editor/save/resolver/zoom 전체112/112·native GS1 6/6 통과. 변경2Dart 및 복구한zoom/settings analyze 오류·경고 없음(기존 material info4), git diff --check 통과. compile 실패했던 material_ui 전환은 복구됐으며 모든 전환소스가 HEAD와 같아 기능커밋에 별도source 변경 없음.
- 1.8.40→1.8.41 PATCH(국소 GS1 포함목록 UI/입력 수정, DB/저장/API 호환 유지), README 반영. **관련5파일 분리커밋 완료: `223f253d`**, push 없음. app.dart/기존 lock4개만 dirty 유지·제외. 해시 기록 후속 handoff 커밋은 버전 재증가 없음.
- 다음 사용자 확인: 포함목록 우측 버튼에서 GS1AI1/GS1AI2 선택→선택 적용→속성 적용→저장→재열기/품목 값의 복수AI 조합 확인. 직접 #GS1AI1#GS1AI2 입력도 적용 가능. 운영DB·실물인쇄/스캐너 앱 미실행, 2D 사용자정의 UI 변경 없음.

## 완료: GS1이 일반 바코드로 인식 (1.8.40)
- 제출 로그의 실제120×60.0189 geometry 검증 완료. GS1-128 최소 bitmap 폭138 보존(배치 폭120/높이60/막대38 유지·caption X비율 보정), DM quiet zone 1module 추가. 작은 DM의 Dart 감지 실패는 독립 native가 전체 caption 포함 PNG를 정확한 GS1 HRI로 읽는 것과 구분함. 불필요한 DM 정수배 확대 실험은 제거. 120px 회귀는 native 전용, 큰 크기 회귀에서 AIM3종 직접확인 유지.
- 제출 로그1.8.22/이미지의 Data Matrix ]d1→정상]d2 확인. resolver는 AI/값/구분자를 조합하지만 GS1 여부가 renderer에 전달되지 않으며 flutter_zxing EncodeParams에는 GS1 모드가 없음.
- 실제 FNC1/GS1 QR 모드 지원 encoder를 GS1 경로에만 추가하고 CODE128/QR/DataMatrix 외 UI·resolver에서 차단 완료. 일반 바코드 경로/스캔값/사용자 변경 유지, 운영DB·실물인쇄 미실행.
- 기존 사용자 pubspec.lock 변경은 보존하면서 새 의존성 charset/zxing_lib16줄만 분리 커밋 완료.
- GS1 전용 zxing_lib encoder 추가(일반 native 경로 유지), CODE128 선두/구분 FNC1·QR first-position·DM compact GS1 설정. gs1BarcodeFormats 공통 whitelist, request/연결옵션/저장 metadata/품목 projection/속성 렌더 전달. GS1↔일반 연결-only도 bitmap 재생성, 일반↔일반 기존 metadata-only 유지.
- 실제 PNG의 ]C1/]Q3/]d2 및 AI 구분자 roundtrip 통과. QR alpha의 %→%% 처리 추가. Dart 디코더가 %% 뒤 마지막 문자를 누락하는 별도 library bug 확인, 독립 native decoder는 GS1으로 인식해 (01)/(10) HRI와 LOT%X 원문을 보존함. 일반 ]C0/]Q1/]d1 native 경로도 유지 확인.
- GS1 삽입/속성 허용3형식, 기존 저장라벨3형식→품목GS1 전달, 연결mode전환/codec/undo 회귀 focused5/5 통과. 1.8.39→1.8.40 PATCH(기존 라벨/API 호환을 유지하는 GS1 인코딩 국소 수정)/README 반영.
- 최종 관련7파일 선택 회귀 기본171통과/native전용2skip·native173통과. 실제 재현GTIN/AI구분자/말미%/3AIM·일반형식/삽입/속성/품목·인쇄이미지 변환 포함. 변경14Dart analyze 오류·신규경고 없음(기존 warning10/info11). 최종 소규모 포맷 후 GS1 focused native3/3 및 공백검사 재통과.
- **관련18파일 분리커밋 완료: `d9e99666`**, push 없음. 사용자 기존lock4개/app.dart만 dirty 유지. 해시 기록 후속 handoff 전용 커밋은 버전 재증가 없음.
- 다음 사용자 확인: 세 GS1 연결 개체를 저장한 뒤 품목 GTIN을 입력하여 미리보기/실물 스캐너의 GS1 판독 확인. 실물 출력/스캐너 앱 확인은 미실행이며 화면에서 작은 개체는 실제 인쇄 크기·해상도별 판독 품질 확인 필요.

## 완료: QR 사람이 읽는 텍스트 하단 잘림 (1.8.39)
- 공용라벨/품목 공통 renderer: 텍스트 영역은 이미 예약했지만 native encode 결과를 요청 width/height로 읽어 더 큰 bitmap의 하단을 자름. 실제 반환 width/height로 전체를 읽고, 누락·잘못된 치수/byte 수 불일치는 명시적 오류 처리. native buffer는 반드시 정사각이라는 가정 없이 처리함.
- 2D bitmap을 비율 유지 fit하고 QR 4-module quiet zone으로 하단 글자와 분리. 기존 개체 폭·높이/폰트/scan data/1D 지정 막대 높이 유지. 글자 표시를 켜면 남은 영역에 맞춰 QR이 작아질 수 있음. README에 동작/검증 방법 기록.
- 40x40 상·하단 marker fixture 수정 전 가로120·세로12 ink로 실패/수정 후 통과. 실제 native QR는 치수/비율 수정만으로 글자 표시 PNG decode가 실패하는 caption 인접 문제도 확인하여, QR 여백 적용 후 원래 ITEM payload decode 성공.
- QR/DataMatrix × 명시높이/자동높이 × 표시/미표시 8조합의 전체 body/별도 caption/native decode와 native 치수 오류 회귀 포함. 관련 barcode/QR/GS1/2D **기본47/47·native47/47 통과**(동일47개 테스트, 중복 집계하지 않음). native 플래그 HEIGHT/2D/GS1을 모두 켜 실제 저장 템플릿→품목 렌더 및 인쇄용 이미지 변환도 확인, 실물인쇄 없음.
- 변경2개 Dart analyze 오류·경고 없음, 기존 material deprecation info2개만 유지. 새 unnecessary_import 제거, git diff --check 통과. 1.8.38→1.8.39 PATCH(국소 bitmap/배치 오류 수정, 저장/API 호환 유지), **관련5파일 분리커밋 완료: `db8fed2d`**, push 없음. 해시 기록 후속 문서 전용 커밋은 버전 재증가 없음.
- native Debug decoder가 CWD에 thresholds_new.pnm을 생성함(이번 테스트 160x177 fixture 치수와 생성시각 확인). 새 회귀의 동기 native decode만 고유 임시 디렉터리로 격리하고 finally로 CWD 복원/임시 폴더 제거. 격리 후 focused 기본/native 각2/2·analyze 재통과, root 생성물 시각 불변 확인 후 이번 생성물·실행 로그 제거 완료.
- 운영DB/앱/실물인쇄 실행하지 않음. 다음 사용자 확인: 공용라벨 QR 연결 삽입/속성의 글자 표시 켜기→저장→품목관리에서 전체 QR/하단 글자 분리 확인. 사용자 app.dart/lock4개 유지·제외.

## 완료: 2D바코드 연결 ID 적용 및 속성 종료 오류 (1.8.38)
- 제출 로그 버전1.8.22. 저장된 workbook2개 비교: 직접삽입 #2DBARCODE/qrCode/ITEM은 유지되지만, 연결안함1234/code128 개체는 두 저장 모두 barcodeObjectId 없음. 품목 미리보기의 직접삽입 QR은 실제렌더 성공하므로 삽입 자체의 전면 실패로 단정하지 않음.
- 일반 renderer 성공의 실제 속성 UI 연결/codec/재선택은 수정 전에도 통과. 연결ID-only가 이미지 재생성 성공에 종속되는 경로와, 제출로그의 property dispose→unregisterActiveObjectPropertyDraft→notifyListeners가 locked tree의 AnimatedBuilder에 setState하는 예외 확인.
- renderer 실패의 연결ID-only 회귀 및 panel dispose의 locked tree 회귀2건 모두 수정전실패/수정후통과. ID-only는 기존 updateSelectedImage/wouldUpdateSelectedImage를 통해 metadata만 적용하고 draft 제거, 기존 bitmap/geometry/format 및 명시적Apply/undo·redo 유지. 다른 속성변경은 기존원자적렌더·failure/stale 경로 유지. property dispose는 draft동기제거/알림만frame이후·disposed controller 알림금지.
- 직접삽입 EAN13/QR의 연결·타입별 입력UI·placeholder(ITEM), 앱 save archive→품목별 실제값/기존개체형식 유지 포함 focused5/5 통과. 삽입/기존 QR 데이터 resolver는 이미 정상이라 중복 production 변경 없음.
- 최종 fortune_object_controller/fortune_barcode_dialog/label_sheet_toolbar/item_code_data_resolver의 barcode/Barcode/QR/GS1/property/draft 선택 **112/112 통과**. 변경5개Dart analyze: 신규 오류·경고 없음. canvas 기존미사용 warning10개/기존 material info5개는 Git baseline/blame/변경hunk로 확인, 기본 --no-fatal-infos exit1 후 기존경고 허용 --no-fatal-warnings 병행 exit0. unrelated 경고 제거/전체리팩터링 하지 않음. IDE도 canvas의 동일 기존미사용 진단만 남고 나머지 변경파일/pubspec 오류 없음.
- 1.8.37→1.8.38 PATCH(국소 연결적용/종료알림 버그수정, DB/저장/API 기존호환 유지), README 연결만 변경할 때 형식·이미지 유지 설명 추가. **관련8파일 분리커밋 완료: `0cb25d61`**, push 없음. 해시 기록 후속 문서 전용 커밋은 버전 재증가 없음.
- 다음 사용자 확인: 2D키워드 직접삽입→저장→품목 미리보기, 연결안함1234의 연결ID만#2DBARCODE로 변경/적용→저장/속성 재열기/품목별값 갱신, 속성창 닫기 오류 없음 확인. 기존CODE128은 연결만으로QR로 바뀌지 않으며 QR 출력이 필요하면 개체형식 직접선택. 운영계정/앱/실물인쇄 재현은 미검증.
- 운영DB/앱/실물인쇄 미실행, 사용자 app.dart/lock4개 유지·제외.

## 완료: 빈 바코드 스캔 원본 오류 안내 (1.8.37)
- 제출 로그 버전1.8.22 및 이미지 확인. 1번째 정상렌더의 실제data123/하단caption1238, 5번째data1234/caption11로 서로 다른 값 확인. 오류 품목은 인코더 호출/실패 로그가 없고 이미지 메시지는 resolver의 빈data 검사 메시지와 일치.
- 기존 README/항목편집 UI/ItemCodeDataResolver/인접 회귀는 사용자 정의 text를 **하단 글자 전용, 스캔값은 원본 유지**로 명시. 따라서 같은 기본/하단 글자만으로 실제 스캔 원본이 같다고 판단할 수 없으며, 정의text 자체는 정상 품목에 적용되어 있음.
- 제출 save XML의 BARCODE는 CODE128/qrCreateType0(기본), 저장된 barcodeText는#TEST 확인. 사용자 선택 keep-caption-only: 기존 스캔값 유지, 원본이 비었을 때 오류 원인 안내 개선 승인.
- 기본1D 빈 스캔원본일 때만 resolver 메시지를 원본빈값/품목 바코드값 입력 안내로 변경. 정의text가 있으면 하단글자전용·스캔값대체불가 설명 추가. 다른 형식/QR/GS1 오류와 데이터 검증·발행차단은 유지.
- 원본빈값+정상 caption/빈 caption 회귀2건 및 정식 TColumnContent 조회의 같은caption 정상→빈원본→정상 미리보기 회귀1건, 수정 전 모두기존메시지로 실패/수정 후3/3 통과. 빈원본은 인코더 미호출·오류 placeholder 유지, 정상은원본스캔값/하단값 별개 및 template 불변 확인.
- 최종 item_code_data_resolver/label_sheet_toolbar/label_column_edit_dialog/label_sheet_barcode_height의 barcode/Barcode/caption/QR/GS1 선택 회귀 **89/89 통과**. 변경 Dart3파일 analyze --no-pub --no-fatal-infos 오류/경고 없음(기존 material import info1건, git blame 확인). IDE 변경파일/pubspec 오류 없음, 공백검사 통과.
- 1.8.36→1.8.37 PATCH(국소 오류 안내 수정, DB/스캔/저장 계약 유지), README 원인과 입력 안내 보강. **관련6파일 분리커밋 완료: `f8adcf9c`**, push 없음. 해시 기록 후속 문서 전용 커밋은 버전 재증가 없음. 운영DB 원본조회/데이터수정/실제인쇄 미실행.
- 다음 사용자 확인: 같은 하단글자라도 BARCODE 원본이 빈 품목은 원본빈값/바코드값 입력 안내, 정상 품목은 원래 스캔값·정의text 하단글자 유지. 실제 계정·운영DB의2/6번째 원본값과 실물 출력은 미검증.

## 완료: 항목편집 저장의 불필요한 SQL 축소 (1.8.36)
- 제출 키워드 삭제 지연 로그 버전1.8.22 확인. transaction 시작09:36:42.251513→완료09:40:10.001403(207,749ms), 이후 capability 재조회13ms. 긴 대기는 저장 batch 실행/결과 처리 구간이며 UI 목록 캐시 문제가 아님. 서버 실행계획·인덱스·잠금 대기는 운영DB 미접속으로 미확인.
- 모든 저장에 본 테이블 필드 UPDATE36개를 생성하던 SQL을 실제 변경 필드만 생성하도록 수정. 전체삭제17건은 해당UPDATE0개, 일부삭제12건/남은5건 순서만 변경은1개. 신규0건이면 기존/자동갱신 품목의 내용 INSERT 제외, GS1 신규/관련 변경이 없으면 빈 GS1 수정 batch 제외. 삭제 대상의 GS1 정리는 유지.
- 기존 snapshot 잠금·충돌 검사, ELEMENT 보조행 생성, 삭제·최종순서·신규ID mapping 검증, 원자적 트랜잭션·롤백 보존. 신규등록/GS1 변경/필수등록 변경의 기존 저장 SQL과 커밋불명·재조회실패 오류 처리 유지. 승인 없는 인덱스/DDL/타임아웃/쓰기 재시도 도입 없음.
- labelColumnSave의 saveStarted/saveFinished/reloadStarted/reloadFinished 진단 추가. 완료 이벤트 elapsedMs/success로 저장과 화면재조회 대기 구분. 신규·수정·삭제 건수 및 거래처 command 유무만 기록하고 입력값/인증정보 추가 기록 없음. 공통 ODBC executeMs/fetchMs 진단은1.8.30부터 이미 존재.
- 삭제 회귀2건 수정 전 불필요한UPDATE로 실패, 수정 후통과. 단계 대기 중 로그 순서/시간 필드·성공 기록 회귀 추가, 기존 커밋불명/재조회실패 회귀에 실패 기록 검증 보강.
- 최종 label_column_save/common_label_manage/label_column_edit_dialog/home_page_manager_session/db_transaction/db_client 6파일 **137/137 통과**. 변경 Dart3파일 analyze --no-pub --no-fatal-infos 오류/경고/info 없음. IDE 변경파일/pubspec diagnostics 오류 없음, 공백검사 통과.
- 1.8.35→1.8.36 PATCH(기존 저장 batch의 불필요 처리 제거 및 직접진단, 저장/API 계약 유지). README 저장 최적화와 진단 안내 갱신. **관련6파일 분리커밋 완료: `64e4a786`**, push 없음. 해시 기록 후속 문서 전용 커밋은 버전 재증가 없음.
- handoff의 종료된 상세 이력은 정리. 이전 검증·구현 상세는 직전 Git 버전 및 아래 기능 커밋에서 추적.

## 다음 확인: 실제 저장 지연 재측정
- 1.8.36에서 영양성분 키워드 전체/일부 삭제 후 적용·저장 시간과 사용항목 갱신, 남은 항목 순서, 미저장 공용라벨 셀 유지 확인.
- 새 로그의 labelColumnSave saveFinished/reloadFinished elapsedMs와 ODBC resultTiming executeMs/fetchMs 비교. 개선된 SQL 생성은 검증했으나 **운영DB 저장시간 개선 수치 및207초 지연의 구체적 서버 원인은 미검증**. 잠금/인덱스 원인으로 단정하지 않음.
- 여전히 긴 경우 사용자 승인하에 운영DB의 읽기전용 실행계획·관련 인덱스·blocking/wait 증거 확보 후 별도 변경 판단. DB isolate는 요청을 순차 실행하므로 긴 저장은 뒤따르는 DB 요청도 대기시킬 수 있음. 원인 확인 없이 연결 병렬화/자동 재시도/실제삭제를 하지 않음.

## 최근 완료
| 버전 | 변경 | 기능 커밋 |
|---|---|---|
| 1.8.35 | 영양성분표 삽입 후 등록삭제가 사용항목에 반영되는 캐시 탭 회귀. 표 셀·미저장 상태·undo/redo 유지,108건 통과 | 1748bca8 |
| 1.8.34 | columns 재조회 성공 시 캐시된 공용라벨 TabData.content만 같은 key로 갱신. 최신 필수등록/항목명과 정식 controller·셀·dirty·선택탭 유지,107건 통과 | a72126a8 |
| 1.8.33 | 기존 ModelessDropdownFormField로 관리자 발행내역 거래처 입력검색. 선택만으로 재조회/결과초기화하지 않음,18건 통과 | 454db09f |
| 1.8.32 | 조회 조건 변경 시 재검색 전까지 시트·누계·미리보기 유지,26건 통과 | 15982112 |
| 1.8.31 | 일반 거래처 검색 옵션/DAO 거래처 범위 제한, 승인된 security-review HIGH 수정,29건 통과 | 588b3bb3 |
| 1.8.30 | 행번호 lazy 렌더·auto-fit 첫200행·ODBC 빈셀 추가버퍼 제거 및 실행/수신 시간 진단,147건 통과 | 977058e0 |

## 보존할 상태 및 주의
- 상시 규칙은 [SESSION_RULES.md](SESSION_RULES.md). 검증·버전 갱신·관련변경 커밋, 기능 해시 기록 후속 handoff 커밋은 버전 재증가 없음. push하지 않음.
- 사용자 변경 [lib/core/app.dart](lib/core/app.dart), 루트 및 third_party/fortune_sheet·mssql_connection·r_get_ip의 pubspec.lock4개 보존·stage/commit 제외.
- 승인 없는 운영DB 변경/실제인쇄 금지. 이번 작업은 운영DB접속/DDL/실제삭제/앱/실물인쇄 미실행. SQL Server2017/DB 호환성100 유지. 인증정보·DB 주소·첨부 증거를 문서/코드/메모에 기록하거나 외부 전송하지 않음.
- 이전 승인 인덱스 IX_BM_RICH_PRINT_LOG_CustomerDate의 keys(RICH_CUSTOMER_ID,RICH_DATE_YYYYMMDD), INCLUDE RICH_DATETIME 유지. 이번 인덱스 변경 없음.
- Flutter 테스트 프로세스 동시실행 금지(test_cache 충돌). spinner 뒤 모달은 bounded pump 사용. lazy 속성 패널은 해당 ListView를 명시적으로 스크롤.
- 기존 unrelated 실패: ANSI RTF 변환 딸기→딪기, LoginLogDAO IP truncate 계약. 이번 요청에서 수정하지 않음.

## 남은 별도 이슈: GoDEX G500 역상 흰 획 소실
- **미해결**. 사용자 새 증상을 먼저 처리. 인쇄 원본은 라벨 시트이며 RTF 직접 출력/시트 RTF 재변환으로 돌아가지 않음.
- 1.3.129 native 드라이버 PRN 생성→원본 RAW 제출은 배치 중복/분할 개선 근거일 뿐 역상 품질 해결 근거가 아님. 이전 RAW 인쇄 승인은 해당1회에 한하며 추가 인쇄는 매번 승인 필요.
- 파일 재생의 역상 흰 픽셀1,266/1,427·손실0은 실제 종이 결과와 동등함을 보장하지 않음. 시트 요청/드라이버 PRN/RAW/실물을 구분해 판정.
- DisplayBand,120/121twip 반올림,회색조/팽창,공백 장평,농도·속도,DirectWrite/GGO/FreeType,whole-page EMF 등 이미 실패한 접근 반복 금지. 저장 시트 글자 강제 확대/재생성·저장 금지.
- 재개 지점은 [doc/godex_inverse_resume.md](doc/godex_inverse_resume.md)와 Git 이력. 과거 증거 .tmp/IMG_20260912_0007.png, .tmp/IMG_v0.Legacy_print.png, .tmp/log/app_2026-09-12_20-56-09.log는 이번에 존재/내용 재검증하지 않음.
- IMG_20260912_0006.png, actual_request_v127_replay.prn, img0006_driver_v129.prn, v1.3.127_1789202935380639_0.bin은 이전 정리 시 없었음. 오래된 파일/픽셀 기록을 현재 재검증 결과로 표현하지 않음. .tmp 증거는 Git 포함/외부 전송 금지.
