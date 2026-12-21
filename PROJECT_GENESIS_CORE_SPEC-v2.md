# PROJECT GENESIS: 불변 코어 아키텍처 및 클래스 명세서 (Core Specification v2)

## 1. 아키텍처 설계 대원칙
본 시스템은 **시뮬레이션 코어(Core)**와 **프레젠테이션 뷰(View)**를 완벽히 분리하여, 향후 렌더링 엔진 교체, GPU 컴퓨트 셰이더 가속, 헤드리스(Headless) 전용 서버 분리에 대응할 수 있도록 설계한다.

1. **노드 독립성 (Node-Free Core):** `src/core/` 하위의 모든 클래스는 Godot의 `Node`를 상속받지 않으며, 순수 데이터 컨테이너(`RefCounted` 또는 `Resource`)로만 구현한다.
2. **하드코딩된 생물/행동 클래스 금지:** `Animal`, `Human`, `Eye`, `Hand`, `Eat()`, `SaveSkill()` 같은 도메인 특화 클래스를 절대 생성하지 않는다. 모든 물질과 생명, 유전 정보, 기억은 `ParticlePool` 내 입자 인덱스와 `BondGraph` 연결 구조로만 존재한다.
3. **데이터 주도 법칙 (Data-Driven Physics):** 입자의 물리 상수는 코드가 아닌 `ParticleDefinition` 리소스 배열에 정의되며, 물리 솔버는 이 상수 테이블만 참조한다.
4. **물리적 유전 및 계승 (Physical Heredity):** 사용자의 운영 방식(행동 습관)은 별도의 DB 스킬 트리가 아니라, 신경 입자 간 결합 전도율(`bond_conductance`)의 물리적 변화가 자기촉매 복제 입자 사슬(DNA)에 전사되어 후대 입자 클러스터로 복제되는 자연 법칙으로 구현한다.

---

## 2. 불변 디렉토리 구조 (Immutable Directory Layout)

```text
res://
├── data/
│   └── particles/               # 우주를 구성하는 기본 입자 정의 리소스 (.tres)
├── src/
│   ├── core/                    # [불변 코어] 순수 물리·화학·신경 시뮬레이션 (Node 상속 금지)
│   │   ├── constants/           # 우주 물리 상수 및 입자 테이블 로더
│   │   ├── world/               # 공간 격자, 청크, 중심핵 에너지원, 파동 필드
│   │   ├── matter/              # 대량 입자 데이터 풀(SoA 구조) 및 화학·신경 결합 그래프
│   │   ├── solvers/             # 중력, 열전도, 상변화, 탄성 역학, 화학/복제 반응, 신경 가소성 솔버
│   │   └── interface/           # 외부(뷰/네트워크/AI)에서 코어에 접근하는 유일한 API 게이트웨이
│   ├── genesis/                 # 창세기 고속 시뮬레이션 컨트롤러 및 스냅샷 직렬화
│   ├── view/                    # [프레젠테이션] Godot 노드 기반 렌더링 및 감각 번역기
│   │   ├── god_observer/        # 개발자용 전체 행성 단면, 열화상, 질량 보존 모니터 뷰
│   │   └── neural_link/         # 플레이어가 빙의된 입자 군집의 감각 신호만 시각화/청각화하는 뷰
│   └── network/                 # 멀티플레이 서버 동기화, 계보(Lineage) 추적, 헤드리스 서버 런처
└── tools/                       # 창세기 시드 테스트 및 타임랩스 추출 에디터 툴
```

---

## 3. 불변 핵심 클래스 명세 (Core Class Definitions)

향후 코드가 확장되더라도 아래 핵심 클래스들의 책임과 인터페이스 구조는 변경하지 않는다.

### 3.1 `ParticleDefinition` (`Resource`)
우주를 구성하는 기본 입자(원소 및 기능성 거대 분자)의 불변 물리 상수를 정의한다.
* **책임:** 입자 타입별 고유 물리/화학적 성질 보관.
* **주요 속성:**
  * `type_id: int` (입자 고유 식별자: 구조체, 에너지원, 촉매, 유전정보 사슬, 광감응, 수축근, 신경전도 등)
  * `mass: float` (단위 질량)
  * `max_bonds: int` (최대 화학 결합 가능 수)
  * `melting_point: float` / `boiling_point: float` (상변화 온도 임계치)
  * `thermal_conductivity: float` (열전도율)
  * `elastic_modulus: float` (탄성 및 파단 강도)
  * `photo_sensitivity: float` (광자 충돌 시 전위 발생 계수)
  * `contractility: float` (전위 수신 시 결합 길이 수축률)
  * `plasticity_rate: float` (반복 전위 통과 시 결합 전도율 변화 계수 - 학습 및 각인)

### 3.2 `ParticlePool` (`RefCounted`)
수십만 개의 입자를 캐시 친화적이고 GPU Compute Shader로 즉시 전송할 수 있도록 **SoA(Structure of Arrays)** 형태로 관리하는 메모리 풀이다.
* **책임:** 행성 내 모든 입자의 실시간 물리 상태 저장 및 질량 보존 검증.
* **주요 속성:**
  * `count: int` (행성 내 총 입자 수 - 불변 상수)
  * `type_ids: PackedInt32Array` (각 입자의 `ParticleDefinition` ID)
  * `positions: PackedVector2Array` (2D 공간 좌표)
  * `velocities: PackedVector2Array` (속도 벡터)
  * `temperatures: PackedFloat32Array` (입자별 현재 온도)
  * `electric_potentials: PackedFloat32Array` (입자별 현재 신경/전기 전위)
  * `stored_energies: PackedFloat32Array` (내부 화학 결합 에너지)
  * `lineage_ids: PackedInt32Array` (자기촉매 복제 시 부모 사슬로부터 전사되는 계보 식별 해시 - 0은 무생물)

### 3.3 `BondGraph` (`RefCounted`)
입자들 간의 물리적·화학적 결합(고체 결정, 세포막, 골격, 근육, 신경망, DNA 사슬)을 관리하는 그래프 구조다.
* **책임:** 입자 간 스프링-댐퍼(Spring-Damper) 결합 유지, 임계 응력 초과 시 결합 파단, 촉매 조건 충족 시 신규 결합 및 복제 사슬 생성.
* **주요 속성:**
  * `bond_a: PackedInt32Array` / `bond_b: PackedInt32Array` (결합된 두 입자의 인덱스 쌍)
  * `rest_lengths: PackedFloat32Array` (평형 결합 길이 - 수축 입자의 경우 전위에 따라 동적 변화)
  * `bond_energies: PackedFloat32Array` (결합 강도 및 해리 에너지)
  * `bond_conductances: PackedFloat32Array` (신경 전위 전도율 - 사용자의 운영 패턴에 따라 물리적으로 강화/약화되며 복제 시 자손에게 전사됨)

### 3.4 `WorldField` (`RefCounted`)
입자가 아닌 연속체 필드(중력장, 행성 중심핵 열원, 항성 복사광, 음파/압력 파동)를 관리하는 공간 격자다.
* **책임:** 입자에 외부 물리력을 가하고 광자 및 진동 에너지를 공간상에 전파.
* **주요 속성:**
  * `grid_size: Vector2i` (공간 분할 해상도)
  * `core_center: Vector2` / `core_temperature: float` (중심핵 위치 및 방출 열에너지)
  * `gravity_field: PackedVector2Array` (격자별 중력 가속도 벡터)
  * `photon_flux: PackedFloat32Array` (격자별 빛의 세기)
  * `pressure_wave: PackedFloat32Array` (격자별 매질 압력 및 진동 파동)

### 3.5 `PhysicsSolver` (`RefCounted`)
매 틱(Tick)마다 `ParticlePool`, `BondGraph`, `WorldField`를 순회하며 4대 불변 자연 법칙을 연산하는 실행 엔진이다.
* **책임:** 모든 물리·화학·생물·유전 현상의 단일 계산 파이프라인 실행.
* **핵심 메서드 (불변 파이프라인 순서):**
  1. `step_external_fields(dt: float)` : 중력, 중심핵 열 방출, 태양 복사광 갱신
  2. `step_thermodynamics(dt: float)` : 인접 입자 및 필드 간 열전도, 상변화 상태 갱신
  3. `step_chemical_and_replication(dt: float)` : 온도·압력·촉매 조건에 따른 결합 생성/해리 및 자기 복제 처리 (복제 시 부모 클러스터의 `bond_conductances`와 `lineage_id`를 돌연변이 오차와 함께 자식 사슬로 전사)
  4. `step_neural_and_plasticity(dt: float)` : 감각 입자의 전위 생성, 결합 그래프를 통한 전기 신호 전파, 반복 활성화 경로의 `bond_conductances` 물리적 강화(운영 방식의 DNA 각인)
  5. `step_mechanics_and_collisions(dt: float)` : 수축 입자의 길이 변화, 스프링 장력, 입자 간 탄성 충돌 및 위치 적분

### 3.6 `NeuralPort` (`RefCounted`)
플레이어 클라이언트(또는 접속 종료 시 각인된 신경망 자율 동작)가 특정 입자 군집(생명체)에 빙의하고, 수명 종료 시 후대 개체로 연결을 계승하는 유일한 입출력 인터페이스다.
* **책임:** 코어 내부 로직을 침범하지 않고, 지정된 신경 입자 클러스터의 전위 데이터 입출력 및 동일 계보(`lineage_id`) 후대 개체로의 자동 전이 관리.
* **핵심 메서드:**
  * `bind_cluster(root_particle_idx: int) -> bool` : 지정된 신경 입자 네트워크에 접속 및 현재 `lineage_id` 등록
  * `read_sensory_potentials() -> Dictionary` : 클러스터 내 감각 입자(광감응, 압력감응, 화학감응)들의 현재 전위 배열 반환
  * `inject_motor_impulse(target_node_indices: PackedInt32Array, voltage: float) -> void` : 플레이어 조작 입력을 운동/수축 입자 연결 노드의 전위로 주입 (주입된 신호는 `step_neural_and_plasticity`를 통해 자연스럽게 신경 가소성 및 DNA 전사에 반영됨)
  * `is_cluster_alive() -> bool` : 현재 빙의된 신경 네트워크의 에너지 대사 및 결합 무결성 유지 여부 확인
  * `find_descendant_cluster() -> int` : 현재 개체의 사멸 또는 번식 후, 동일한 `lineage_id`를 가진 생존 후대 입자 클러스터의 루트 입자 인덱스를 탐색하여 반환 (없을 경우 `-1` 반환 -> 무작위 재빙의 트리거)

### 3.7 `SimulationEngine` (`RefCounted`)
전체 시뮬레이션의 생명주기, 시간 배속(창세기 모드 vs 실시간 모드), 스냅샷 직렬화를 총괄하는 최상위 파사드(Facade) 클래스다.
* **책임:** `View` 레이어와 `Network` 레이어가 코어에 접근하는 단일 진입점.
* **핵심 메서드:**
  * `initialize_cosmos(seed: int, element_ratios: Dictionary) -> void` : 우주 초기 원소 배치
  * `advance_ticks(tick_count: int, dt: float) -> void` : 지정된 틱 수만큼 물리 법칙 연산 (창세기 모드에서는 수천 틱 일괄 실행)
  * `export_snapshot() -> PackedByteArray` : 현재 행성의 모든 입자, 결합, 필드 상태를 바이너리로 직렬화
  * `import_snapshot(data: PackedByteArray) -> void` : 검증된 창세기 행성 스냅샷 로드
  * `verify_conservation() -> Dictionary` : 총 질량 및 총 에너지 보존 오차율 검증 리포트 반환
