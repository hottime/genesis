# PROJECT GENESIS: 데이터 다이어그램 및 시스템 운영 구조도 (Architecture & Operations)

본 문서는 `PROJECT GENESIS`의 데이터 흐름(SoA 메모리 구조, 유전·신경 전사 파이프라인)과 창세기(Genesis) 시뮬레이션부터 라이브 멀티플레이 운영까지의 전체 시스템 아키텍처를 시각적 다이어그램과 명세로 정의한다.

---

## 1. 핵심 데이터 구조 및 관계 다이어그램 (Data Diagram)

하드코딩된 생물/문명 클래스 없이 오직 **입자 풀(`ParticlePool`)**과 **결합 그래프(`BondGraph`)**, 그리고 **연속체 필드(`WorldField`)**만으로 물질, 생명, 학습, 유전이 표현되는 데이터 관계도이다.

```mermaid
erDiagram
    PARTICLE_DEFINITION ||--o{ PARTICLE_POOL : "defines physical constants"
    PARTICLE_POOL ||--o{ BOND_GRAPH : "connects pairs (bond_a, bond_b)"
    WORLD_FIELD ||--o{ PARTICLE_POOL : "applies gravity, heat, photons"
    PARTICLE_POOL ||--o| NEURAL_PORT : "binds living cluster via lineage_id"

    PARTICLE_DEFINITION {
        int type_id PK "입자 고유 타입 (구조, 촉매, 광감응, 수축, 신경 등)"
        float mass "단위 질량 (불변)"
        int max_bonds "최대 결합 가능 수"
        float melting_point "녹는점 임계치"
        float boiling_point "끓는점 임계치"
        float thermal_conductivity "열전도율"
        float elastic_modulus "탄성 및 파단 강도"
        float photo_sensitivity "광전위 변환 계수"
        float contractility "전위 수신 시 수축률"
        float plasticity_rate "신경 가소성 학습률"
    }

    PARTICLE_POOL {
        int index PK "입자 고유 인덱스 (0 ~ N-1)"
        int type_id FK "ParticleDefinition 참조"
        Vector2 position "2D 공간 좌표"
        Vector2 velocity "속도 벡터"
        float temperature "현재 온도"
        float electric_potential "현재 신경 전위"
        float stored_energy "화학 결합 내부 에너지"
        int lineage_id "계보 식별 해시 (0=무생물, >0=생명 계보)"
    }

    BOND_GRAPH {
        int bond_index PK "결합 인덱스"
        int bond_a FK "입자 A 인덱스"
        int bond_b FK "입자 B 인덱스"
        float rest_length "평형 결합 거리 (근수축 시 동적 변화)"
        float bond_energy "결합 강도 및 해리 에너지"
        float bond_conductance "신경 전도율 (학습 가중치 & DNA 전사 대상)"
    }

    WORLD_FIELD {
        Vector2i cell_coord PK "공간 격자 좌표"
        Vector2 gravity_vector "중력 가속도"
        float heat_flux "중심핵/지열 열유속"
        float photon_flux "항성 복사광 세기"
        float pressure_wave "매질 압력 및 음파 진동"
    }

    NEURAL_PORT {
        int session_id PK "플레이어 세션 ID"
        int active_root_idx FK "현재 빙의된 신경 클러스터 루트 입자"
        int tracked_lineage_id "추적 중인 계보 해시"
        float[] sensory_buffer "감각 입자 전위 출력 버퍼"
        float[] motor_impulse "플레이어 입력 전위 주입 버퍼"
    }
```

### 1.1 SoA(Structure of Arrays) 메모리 레이아웃 원칙
* 객체 지향(AoS) 방식의 `Particle` 인스턴스를 수십만 개 생성하지 않고, `ParticlePool` 내부에 `PackedFloat32Array`, `PackedVector2Array` 형태의 연속된 배열로 배치한다.
* 이를 통해 CPU 캐시 적중률(Cache Hit)을 극대화하고, Godot 4의 `RenderingDevice`(Compute Shader) VRAM 버퍼로 별도 직렬화 비용 없이 즉시 복사하여 병렬 물리 연산을 수행한다.

---

## 2. 단일 틱(Tick) 물리·생명·유전 데이터 파이프라인

매 프레임(또는 창세기 모드의 고속 루프)마다 `PhysicsSolver`가 데이터를 읽고 갱신하는 단방향 파이프라인이다.

```mermaid
flowchart TD
    START([Tick 시작: dt]) --> F1

    subgraph SOLVER [PhysicsSolver 불변 파이프라인]
        F1[1. step_external_fields<br/>중심핵 지열 방출, 태양 복사광, 중력장 갱신]
        F2[2. step_thermodynamics<br/>인접 입자·격자 간 열전도 및 고체/액체/기체 상변화]
        F3[3. step_chemical_and_replication<br/>촉매 조건 확인 -> 결합 생성/해리 및 자기 복제]
        F4[4. step_neural_and_plasticity<br/>감각 전위 생성 -> 신경망 전파 -> 반복 경로 전도율 강화]
        F5[5. step_mechanics_and_collisions<br/>수축 입자 길이 변형 -> 스프링 장력 -> 탄성 충돌 및 위치 적분]

        F1 --> F2 --> F3 --> F4 --> F5
    end

    F3 -.->|자기 복제 발생 시| DNA[DNA 및 가소성 전사<br/>부모 bond_conductance + 돌연변이 오차 -> 자식 결합에 복제<br/>부모 lineage_id 계승]
    
    PORT[NeuralPort 인터페이스] <-->|감각 전위 읽기 / 운동 전위 주입| F4
    F5 --> CHECK{빙의 개체 생존 여부?<br/>is_cluster_alive}
    
    CHECK -->|생존| END([Tick 종료: View 렌더링 / 스냅샷 갱신])
    CHECK -->|사멸/수명 종료| SUCC[find_descendant_cluster<br/>동일 lineage_id 후대 클러스터 탐색]
    
    SUCC -->|후대 존재| BIND_NEXT[후대 개체로 NeuralPort 자동 전이] --> END
    SUCC -->|후대 단절| BIND_RAND[생태계 내 무작위 야생 개체 재빙의] --> END
```

---

## 3. 전체 시스템 운영 구조도 (System & Operations Architecture)

개발자의 **창세기(Genesis) 행성 생성 단계**부터 **라이브 지속 월드(Persistent World) 서버 운영**, 그리고 **멀티 행성 확장**까지 이어지는 전체 인프라 구조이다.

```mermaid
flowchart LR
    subgraph DEV_PHASE [Phase 1: 창세기 오프라인 검증 환경 (God Observer)]
        SEED[우주 시드 & 원소 비율 설정] --> GEN_CLOCK[가변 타임스텝 고속 연산<br/>수억 년 -> 수십 분 압축]
        GEN_CLOCK --> MONITOR[보존 법칙 & 생태계 모니터<br/>질량/에너지 오차율 0% 검증]
        MONITOR -->|부적합 시 시드 폐기| SEED
        MONITOR -->|지질·생태 순환 안정화 포착| SNAP[(검증된 행성 스냅샷<br/>Binary World State)]
    end

    subgraph LIVE_SERVER [Phase 2: 라이브 지속 월드 서버 (Godot Headless Server)]
        SNAP -->|초기 월드 로드| CORE_ENGINE[SimulationEngine 코어<br/>Rust GDExtension / Compute Shader]
        
        subgraph CHUNK_MGR [동적 공간 청크 스케줄러]
            ACTIVE[활성 청크: 플레이어 빙의 구역<br/>60Hz 정밀 물리·신경 연산]
            DORMANT[비활성 청크: 무인 야생 구역<br/>1Hz 거시 열전도·생태 순환 연산]
        end

        CORE_ENGINE <--> CHUNK_MGR
        CORE_ENGINE -->|매시간 무중단 백업| DB_SNAP[(PostgreSQL / Object Storage<br/>지질 역사 타임캡슐 백업)]
        CORE_ENGINE <-->|실시간 상태 캐싱| REDIS[(Redis 인메모리<br/>계보 추적 & 세션 매핑)]
    end

    subgraph CLIENT_LAYER [Phase 3: 플레이어 클라이언트 (Neural Link View)]
        PLAYER[플레이어 입력<br/>키보드 / 마우스] -->|운동 신경 전위 주입| NET[WebSocket / ENet 동기화]
        NET <-->|NeuralPort API| CORE_ENGINE
        NET -->|감각 입자 전위 데이터 수신| SENSORY[감각 번역기<br/>시각·진동·화학 파동 렌더링]
        SENSORY --> SCREEN[플레이어 화면 출력]
    end

    LIVE_SERVER -.->|행성 포화 시 초기화 없이 신규 행성 오픈| SEED
```

---

## 4. 운영 아키텍처 핵심 전략 요약

1. **이중 해상도 청크 스케줄링 (Active vs Dormant Chunk)**
   * 행성 전체의 수십만 개 입자를 매 프레임 60Hz로 연산하면 서버 부하가 집중된다.
   * `NeuralPort`가 연결된 플레이어 주변 청크는 **60Hz 실시간 정밀 물리**로 구동하고, 플레이어가 없는 원거리 자연 구역은 **1Hz 거시 순환(열평형, 기상 이동, 야생 개체 대사 통계)**으로 전환하여 질량·에너지 보존을 유지하면서도 서버 비용을 절감한다.
2. **접속 종료 시 AI 본능 전환 (Seamless Persistence)**
   * 플레이어가 로그아웃하면 `NeuralPort`의 외부 입력만 차단되며, 해당 생명체 클러스터는 월드에서 사라지지 않는다.
   * 이미 부모로부터 물려받고 플레이어가 훈련시킨 `bond_conductance`(신경 회로 가중치)가 그대로 반사 신경망으로 작동하여 스스로 먹이를 찾고 번식하며 생태계의 일원으로 살아간다.
3. **타임캡슐 백업 및 행성 역사 아카이빙**
   * 라이브 서버의 월드 스냅샷을 주기적으로 압축 저장한다. 이는 치명적인 엔진 버그 발생 시 복구 용도로 쓰일 뿐 아니라, 나중에 행성의 지질 변화와 문명 발자취를 한눈에 보여주는 **행성 연대기 타임랩스** 데이터로 활용된다.
