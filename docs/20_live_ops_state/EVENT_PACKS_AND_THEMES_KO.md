# 종목과 테마 변경 안내

## 순서와 종목 수

[친선전 설정](../../configs/profiles/hyper_stride_v1.playlists.json)의 최상단 `active`를 바꾼다. 각 종목 순위 점수를 합산하며 마지막 종목도 같은 배율이다.

| 값 | 편성 |
|---|---|
| `pentathlon` | 달리기 → 허들 → 글라이더 → 사격 → 격파 |
| `classic` | 달리기 → 글라이더 → 격파 |
| `randomFive` | 활성 종목 중 최대 5개를 중복 없이 뽑는다. 현재는 같은 5개 종목의 순서가 바뀐다. |

`pool`을 비우면 모든 활성 종목이 후보다. `exclude`에는 해당 친선전에서만 뺄 ID를 넣는다. `eventCount`보다 후보가 적으면 가능한 수만큼 진행한다. 후보가 없으면 컴파일이 중단된다. `avoidRecent`는 같은 서버의 직전 친선전 목록을 참조한다.

[게임 설정](../../configs/profiles/hyper_stride_v1.json)의 `stagesOrEvents`에서 `enabledInVerticalSlice`를 끄면 서버 등록과 로비 선택에서 제외된다. 녹아웃의 `tournamentConfig.eventRotation`과 8→4→2 대진은 별도로 관리한다. `ActiveProfile.luau`와 `EventFactories.luau`는 자동 생성된다.

검수 패치 적용 후 녹아웃 순서는 비어 있을 수 없다. 종목을 끌 때는 같은 변경에서 `tournamentConfig.eventRotation`에 남은 해당 ID도 제거한다. 반복 슬롯은 허용한다.

## 새 종목을 조정할 때

| 팩 | 입력과 완주 | 점수 |
|---|---|---|
| `ev08_hyper_hurdle` | 자동 달리기 중 금색 예고에 맞춰 스페이스·점프 버튼을 한 번 누른다. 8개 중 3개 이상 통과해야 한다. | 기본 14.40초. 정확한 점프는 가산 시간 없음, 일반 통과 +0.14초, 실패 +0.65초. |
| `ev07_reflex_sniper` | A·D 또는 좌우 패드로 금색 표적을 맞힌다. 빨간 X는 대기한다. 좌우 모두 한 번 이상, 합계 4회 이상 명중하고 점수가 양수여야 한다. | 12회 중 2회는 금지 표적이다. 명중 1,000점, 빠른 반응 +300점, 3연속부터 +100점, 마지막 명중 +500점, 금지 표적 −600점. 최고 14,300점. |

각 종목의 `parameters`에서 조정한다. 시간은 초 단위다. [판정](../../src/shared/MathCore/TimingTrial.luau), [서버 경기](../../src/server/Events/TimingHeat.luau), [경기장](../../src/server/Visuals/TimingArena.luau), [HUD](../../src/client/UI/TimingHud.luau)를 구분한다. 서버가 수신한 입력과 경기 시각으로 판정한다. 표적 순서는 같은 경기의 모든 레인이 공유한다.

## 시즌 교체

1. 게임 설정의 `worldThemes.active`를 `orbital`, `winter`, `harvest`, `festival` 중 하나로 바꾼다. 추가 시즌은 `presets`에 `deck`, `trim`, `track` 색상 세 개를 `#RRGGBB`로 등록한다. 조작 신호와 금지 표적의 색은 유지한다.
2. 선택 모델은 `assets_runtime/SeasonAssets/<테마 ID>/<논리 키>.rbxm`에 바닥 피벗을 가진 단일 Model로 둔다. Rojo가 `ServerStorage.SeasonAssets`로 연결한다. 예를 들어 `assets_runtime/SeasonAssets/winter/arena_range_backdrop.rbxm`이다. 폴더와 모델 이름은 대소문자를 구분한다.
3. 로비의 `lobbySlots`는 `key`, `anchor`, `offset`(스터드), `yaw`(도), `scale`, `maxParts`로 관리한다. `building_lobby_backdrop`, `decor_lobby_east`, `prop_podium_gold`, `prop_podium_silver`, `prop_podium_bronze`가 등록돼 있다. `arena_hurdles_backdrop`, `arena_range_backdrop`은 각각 160파트 이하다. 달리기 소품은 [AssetRegistry](../../src/shared/AssetRegistry.luau)의 `prop_`, `arena_` 키를 따른다.
4. 시즌 모델이 없으면 기본 `ServerStorage.AssetTemplates`를 찾는다. 대체 모델도 없으면 기존 구조물을 유지하거나 선택 장식을 생략한다. 로비 장식과 새 경기장 배경은 고정·비충돌로 복제한다. 시즌 모델과 모든 자손은 Archivable이어야 한다. 표시되는 파트가 하나 이상 있어야 하며 달리기 소품은 키당 256파트 이하다. 시즌 소품의 충돌·터치·공간 쿼리는 끈다. 스크립트·스폰·상호작용 객체를 모델에 포함하지 않는다. 미리보기는 일부 색상과 기본 구조만 보여준다.

## 검증 순서

프로젝트 루트에서 `python -B tools/qa.py verify`로 설정을 다시 컴파일하고 빌드와 모델을 검사한다. `python -B tools/qa.py simulate`로 수치와 진행을 모의 검증한다. 변경 사항은 새 서버에서 적용한다.

실제 플레이 검증 시 CoreGui 겹침, 작은 화면의 5개 종목 버튼과 점프 버튼, 금지 표적에서 입력 보류, 장벽과 점프 높이, 관전 레인 변경, 결승 재대결을 확인한다. 시즌 모델을 넣었다면 발판 충돌, 간판 여유, 시야와 프레임도 확인한다. 다인 자동 QA는 두 컵을 진행하므로 5종목에서는 `report --wait 720`으로 여유를 둔다.
