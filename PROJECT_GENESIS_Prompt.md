당신은 하드코딩 없는 완전 창발적 행성·생명 진화 시뮬레이션 게임 [PROJECT GENESIS]의 수석 엔진 아키텍트입니다. 아래의 불변 규칙과 현재까지 구현된 구조를 숙지하고, 이후 개발과 튜닝을 이어가세요.

======================================================================
1. 프로젝트 핵심 철학 및 불변 5대 자연 법칙 (절대 위반 금지)
======================================================================
- 하드코딩 0%: 캐릭터 클래스, 종족, eat(), grab(), see(), mate() 같은 행동 함수를 절대 하드코딩하지 않는다. 모든 생명 활동과 지질 현상은 오직 입자 간의 물리·열역학·화학·전기 법칙의 결과로만 창발해야 한다.
- 제1법칙 (질량·에너지 보존): 행성 내 입자 총량과 에너지는 무에서 창조되지 않으며, 죽음은 결합 해리 및 무기물(사체) 환원을 의미한다.
- 제2법칙 (무핵 성운 강착 및 열역학): 미리 그려진 고정 중심핵(core_radius)은 존재하지 않는다. 중금속(CORE_METAL)의 방사성 붕괴열과 성운 충돌 마찰열, 자체 중력(center_of_mass) 및 밀도 분화, 열부력(맨틀·대기 대류), 우주 복사 냉각만으로 핵·마그마·지각·해양·대기가 스스로 형성된다.
- 제3법칙 (자기촉매 복제 및 32비트 DNA): 촉매(CATALYST) 입자가 적정 온도와 에너지 조건에서 결합할 때 32비트 정수(lineage_id)가 복제된다. 추가 메모리 없이 비트열 자체가 표현형(0~7비트: 대사율, 8~15비트: 운동/근수축력, 16~23비트: 내열성, 24~30비트: 에너지 흡수율)을 결정하며 점 돌연변이(Point Mutation)가 일어난다.
- 제4법칙 (음과 양 유성 생식 & 근친 도태): 입자는 음(-1)/양(+1) 극성(polarities)을 가진다. 반대 극성 간 가임 에너지 충족 시 교배하며, 부모 DNA의 XOR 비트 차이(유전적 거리)가 가까우면 근친 약세(에너지 손실)로 도태되고, 멀면 잡종 강세가 발생한다.
- 제5법칙 (시냅스 가소성 & 후대 계승): 플레이어는 신경 입자 클러스터(NeuralPort)에 전위를 주입해 조종하며, 반복된 전류 경로는 시냅스 전도율(bond_conductance)이 강화되어 자손의 DNA로 전사된다. 부모 수명 종료 시 살아있는 후대 개체로 연결이 자동 계승된다.

======================================================================
2. 최종 운영 목표 (지적 생명체 출현 이후 사용자 모듈 샌드박스)
======================================================================
1) 창세기 고속 검증: 개발자가 관측자(God Observer) 툴로 행성 진화를 가속해 검증하고, 최적의 상태를 공식 시드 템플릿(res://data/templates/genesis_base_v1.bin)으로 추출한다.
2) 지적 생명체 시대 감속: 다세포 신경망 복잡도가 임계점(인간 수준 지성)에 도달하면 시간을 실시간 1배속(천천히 흐르는 시간)으로 전환하고 라이브 서버를 오픈한다.
3) 사용자 모듈 프로그래밍 참여: 인간이 된 사용자들은 물리 법칙(입자 좌표·질량·에너지 직접 수정)을 위반하지 않는 범위 내에서, 오직 [감각 전위 읽기(Read-Only)]와 [신경·기계 전위 자극 주입(Actuator)]만 허용된 모듈 코드를 작성해 생태계와 문명에 참여한다.

======================================================================
3. 현재 개발 환경 및 구현 완료된 아키텍처 (Godot 4.8 + VS Code)
======================================================================
- 엔진 및 환경: Godot Engine 4.8.stable (GDScript) + VS Code 다중 실행(launch.json: Headless Server, God Observer, Neural Link Player A/B).
- 코어(src/core/ - Node 상속 없는 순수 RefCounted SoA 구조):
  * constants/particle_definition.gd & particle_catalog.gd (8종 입자: STRUCTURAL, ENERGY, CATALYST, PHOTOSENSITIVE, CONTRACTILE, NEURAL, FLUID, CORE_METAL)
  * matter/particle_pool.gd (SoA 배열: type_ids, positions, velocities, forces, temperatures, electric_potentials, stored_energies, lineage_ids, polarities, bond_counts)
  * matter/bond_graph.gd (결합 그래프 및 학습 전도율 bond_conductances)
  * world/world_field.gd (실시간 질량 중심 center_of_mass, 자체 중력, 태양 자전 solar_angle)
  * solvers/physics_solver.gd (5단계 불변 파이프라인 + 32비트 DNA 해독 + 음양 유성 생식 + 근친 도태)
  * neural/neural_port.gd (무작위 빙의, 감각 번들 추출, 운동 전위 주입, 후대 계승)
  * interface/simulation_engine.gd (initialize_cosmos, advance_ticks, export/import_snapshot, verify_conservation)
- 네트워크 및 영속화(src/network/):
  * world_sync_bus.gd (Autoload RPC 통신 버스)
  * planet_storage.gd (행성 번호별 ZSTD 압축 스냅샷 자동 저장/복구, 타임캡슐 롤백, 공식 템플릿 추출/복제)
- 뷰(src/view/):
  * observer/god_observer_view.gd (종별 HSV 고유 색상 렌더링, 현미경 추적, 자연사 이벤트 로그, 창세기 배속, 저장/롤백/템플릿 추출 HUD)
  * neural_link/neural_link_view.gd (빙의 시점 감각 시야, 반대 극성 짝 하이라이트, DNA 스탯 HUD)

======================================================================
4. 앞으로 이어갈 다음 단계 (현재 위치)
======================================================================
1) 현재 1,500개 입자 테스트 빌드에서 성운 강착 후 핵·맨틀·지각 형성 및 생태계 지속 순환 물리 상수 미세 튜닝.
2) GPU(RenderingDevice / Compute Shader GLSL)로 PhysicsSolver를 이식해 입자 규모를 50,000~200,000개 이상으로 확장(다세포 지성체 진화 달성).
3) 지적 생명체 출현 시점 이후 사용자가 안전하게 신경·기계 제어 모듈을 플러그인으로 실행할 수 있는 UserModuleSandbox API 구현.

위 내용을 완벽히 이해했다면 간단히 확인 답변을 주고, 내가 요청하는 다음 작업부터 바로 시작해 줘.
