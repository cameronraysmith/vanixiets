# Distributed systems in Rust

This section provides Rust-specific implementations for distributed systems patterns.
For theoretical foundations and decision frameworks, see `preferences-distributed-systems`.
For local concurrency patterns, see `./11-concurrency.md`.

## Aggregates in distributed context

Extend the local aggregate pattern (01-FDM Pattern 4) to distributed systems.

### Local vs distributed boundaries

An aggregate is a consistency boundary.
Within a single service, transactions across aggregates are technically possible but discouraged.
Across services, they're architecturally forbidden—use eventual consistency via events instead.

```rust
// Local aggregate - single-service transaction OK
pub struct OrderAggregate {
    order_id: OrderId,
    items: Vec<OrderItem>,
    total: Money,
    // Invariant: total == sum(items.price)
}

// Cross-service coordination - eventual consistency required
pub enum OrderPlaced {
    order_id: OrderId,
    customer_id: CustomerId,
    items: Vec<OrderItem>,
}

pub enum PaymentProcessed {
    payment_id: PaymentId,
    order_id: OrderId,
    amount: Money,
}
```

### Why "distributed transaction across aggregates" fails

Two-phase commit (2PC) across services creates distributed locks and tight coupling.
Compensating transactions (sagas) are more resilient but require careful design.

Prefer choreography (events) over orchestration (commands) when services have clear ownership.
Use orchestration (saga pattern) when you need visibility into multi-step workflows.

### Event sourcing authority model

When aggregate state must be reconstructed from events, the event log is the authority.
Projections are derived views, not the source of truth.

```rust
pub trait EventStore {
    async fn append_events(
        &self,
        stream_id: &StreamId,
        expected_version: Version,
        events: Vec<DomainEvent>,
    ) -> Result<Version, AppendError>;

    async fn read_events(
        &self,
        stream_id: &StreamId,
        from_version: Version,
    ) -> Result<Vec<DomainEvent>, ReadError>;
}

pub struct Aggregate<S> {
    state: S,
    version: Version,
    uncommitted_events: Vec<DomainEvent>,
}

impl<S> Aggregate<S>
where
    S: Default + Apply<DomainEvent>,
{
    pub fn reconstruct(events: Vec<DomainEvent>) -> Self {
        let state = events
            .iter()
            .fold(S::default(), |state, event| state.apply(event));
        let version = events.len();

        Self {
            state,
            version: Version(version),
            uncommitted_events: Vec::new(),
        }
    }
}
```

### Authority and the Decider pattern

The Decider pattern separates pure domain logic from infrastructure concerns by extracting three functions:
- `decide: (Command, State) → Result<Vec<Event>, Error>` - the write authority that validates commands and produces events
- `evolve: (State, Event) → State` - the read authority that reconstructs state from events
- `initial_state: () → State` - provides the starting state

This separation enables testing pure logic without I/O and deploying the same logic to different infrastructure contexts.

```rust
pub struct Decider<C, S, E, Error> {
    pub decide: Box<dyn Fn(&C, &S) -> Result<Vec<E>, Error> + Send + Sync>,
    pub evolve: Box<dyn Fn(S, &E) -> S + Send + Sync>,
    pub initial_state: Box<dyn Fn() -> S + Send + Sync>,
    _phantom: PhantomData<(C, E)>,
}

// Pure domain logic - no IO, no async
impl Decider<OrderCommand, OrderState, OrderEvent, OrderError> {
    pub fn order_decider() -> Self {
        Self {
            decide: Box::new(|cmd, state| match cmd {
                OrderCommand::PlaceOrder { items, total } => {
                    if state.status != OrderStatus::Empty {
                        return Err(OrderError::OrderAlreadyPlaced);
                    }
                    if items.is_empty() {
                        return Err(OrderError::EmptyOrder);
                    }
                    Ok(vec![OrderEvent::OrderPlaced {
                        items: items.clone(),
                        total: *total,
                    }])
                }
                OrderCommand::ShipOrder { shipment_id } => {
                    if state.status != OrderStatus::Placed {
                        return Err(OrderError::CannotShip);
                    }
                    Ok(vec![OrderEvent::OrderShipped {
                        shipment_id: *shipment_id,
                    }])
                }
            }),
            evolve: Box::new(|mut state, event| match event {
                OrderEvent::OrderPlaced { items, total } => {
                    state.items = items.clone();
                    state.total = *total;
                    state.status = OrderStatus::Placed;
                    state
                }
                OrderEvent::OrderShipped { shipment_id } => {
                    state.shipment_id = Some(*shipment_id);
                    state.status = OrderStatus::Shipped;
                    state
                }
            }),
            initial_state: Box::new(|| OrderState {
                items: vec![],
                total: Money::zero(),
                status: OrderStatus::Empty,
                shipment_id: None,
            }),
            _phantom: PhantomData,
        }
    }
}
```

The `decide` function is the write authority: it determines which events can be produced from a command against current state.
The `evolve` function is the read authority: any replica with the same events will derive the same state.
The event log is the pivot between them - the system of record that enables distributed consensus.

### EventSourcedAggregate: connecting pure logic to infrastructure

An `EventSourcedAggregate` wraps a `Decider` and connects it to an event repository, handling the async I/O boundary:

```rust
pub trait EventRepository<C, E, Version, Error> {
    async fn fetch_events(&self, command: &C) -> Result<Vec<(E, Version)>, Error>;

    /// Appends only if the stream's last version is still `expected`, `None` for an empty stream.
    async fn append(
        &self,
        command: &C,
        expected: Option<Version>,
        events: Vec<E>,
    ) -> Result<Vec<(E, Version)>, Error>;
}

pub struct EventSourcedAggregate<C, S, E, Repository, Version, Error> {
    repository: Repository,
    decider: Decider<C, S, E, Error>,
    _phantom: PhantomData<Version>,
}

impl<C, S, E, Repository, Version, Error> EventSourcedAggregate<C, S, E, Repository, Version, Error>
where
    Repository: EventRepository<C, E, Version, Error>,
{
    pub async fn handle(&self, command: &C) -> Result<Vec<(E, Version)>, Error> {
        // 1. Fetch events, keeping the version of the last one (IO)
        let mut expected = None;
        let mut state = (self.decider.initial_state)();

        // 2. Reconstruct state (pure)
        for (event, version) in self.repository.fetch_events(command).await? {
            state = (self.decider.evolve)(state, &event);
            expected = Some(version);
        }

        // 3. Decide new events (pure)
        let new_events = (self.decider.decide)(command, &state)?;

        // 4. Append only if nothing was added since step 1 (IO)
        self.repository.append(command, expected, new_events).await
    }
}
```

**Carry the version the decision was made on into the save.**
Without it, two commands at once can both read the same history, both be allowed, and both be saved, although the first should have made the second impossible.
A store that looks up the newest event while saving does not prevent this: it finds the other command's event and links to it without a conflict.
On a conflict, run `handle` again, so the decision is made on the new history.
Test it with two overlapping commands of which only one may succeed; a test that runs commands one after another, or on a single database connection, cannot show the fault.

This architecture provides:
- Pure business logic testable without infrastructure
- Same `Decider` can be used with different repositories (SQL, EventStoreDB)
- Clear separation between domain (decide/evolve) and effects (fetch/save)
- Composability: deciders can be combined before wrapping in aggregate

The fmodel-rust library provides this Decider pattern with async/effect separation.
Its handler for event-sourced aggregates, `EventSourcedAggregate::handle`, drops the versions it fetched, and the repository's `save` receives only the events (0.9.1, and its main branch in December 2026), so nothing in it makes this check.
A store built on it can still link each new event to the newest one under a uniqueness rule, which keeps the stream a single line; it does not stop a decision made on old history from being saved.
The library's `StateStoredAggregate` does pass the version it fetched to its save.
Use its deciders with a `handle` of your own, as above.
To keep the library's handler, create a repository value for each command that remembers the last version it fetched and appends against it; never share such a value between commands.
See `preferences-event-sourcing` for the theoretical foundations of the Decider pattern and its relationship to algebras and coalgebras.

Reference `./01-functional-domain-modeling.md` for aggregate design within a single consistency boundary.

## Idempotency key pattern

Idempotency keys ensure duplicate requests produce identical results without side effects.
Critical for "at-least-once" delivery semantics in distributed systems.

### Type-safe idempotency keys

```rust
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct IdempotencyKey(String);

impl IdempotencyKey {
    pub fn new(value: impl Into<String>) -> Result<Self, ValidationError> {
        let value = value.into();
        if value.len() < 16 || value.len() > 64 {
            return Err(ValidationError::InvalidLength);
        }
        Ok(Self(value))
    }

    pub fn generate() -> Self {
        Self(Uuid::new_v4().to_string())
    }
}
```

### Storage trait abstraction

```rust
#[async_trait]
pub trait IdempotencyStore {
    async fn store_result(
        &self,
        key: &IdempotencyKey,
        result: &[u8],
        ttl: Duration,
    ) -> Result<(), StoreError>;

    async fn get_result(
        &self,
        key: &IdempotencyKey,
    ) -> Result<Option<Vec<u8>>, StoreError>;
}

// In-memory implementation for tests
pub struct InMemoryIdempotencyStore {
    store: Arc<RwLock<HashMap<IdempotencyKey, Vec<u8>>>>,
}

// Production implementation using Redis
pub struct RedisIdempotencyStore {
    client: redis::Client,
}
```

### Tower/axum middleware integration

```rust
use axum::{
    extract::State,
    http::{Request, StatusCode},
    middleware::Next,
    response::Response,
};

pub async fn idempotency_middleware<B>(
    State(store): State<Arc<dyn IdempotencyStore>>,
    req: Request<B>,
    next: Next<B>,
) -> Result<Response, StatusCode> {
    let idempotency_key = req
        .headers()
        .get("Idempotency-Key")
        .and_then(|h| h.to_str().ok())
        .and_then(|s| IdempotencyKey::new(s).ok());

    let Some(key) = idempotency_key else {
        return Ok(next.run(req).await);
    };

    if let Some(cached_response) = store.get_result(&key).await.ok().flatten() {
        // Return cached response
        return deserialize_response(&cached_response);
    }

    let response = next.run(req).await;
    let serialized = serialize_response(&response);
    store.store_result(&key, &serialized, Duration::from_secs(86400)).await.ok();

    Ok(response)
}
```

Keep middleware focused on coordination—delegate business logic to handlers.

## Saga orchestration pattern

Sagas coordinate multi-step workflows with compensating transactions for rollback.
Use when you need centralized visibility into workflow state.

### Saga as coalgebra: pure event reaction

A Saga is the dual of a Decider: where Decider consumes commands and produces events, Saga consumes events and produces commands.
In categorical terms, Saga is a coalgebra that unfolds events into command streams.

```rust
pub struct Saga<AR, A> {
    pub react: Box<dyn Fn(&AR) -> Vec<A> + Send + Sync>,
    _phantom: PhantomData<AR>,
}

// Pure reaction: Event → Commands
impl Saga<RestaurantEvent, RestaurantCommand> {
    pub fn order_saga() -> Self {
        Self {
            react: Box::new(|event| match event {
                RestaurantEvent::OrderPlaced(e) => vec![
                    RestaurantCommand::PrepareFood(PrepareFoodCommand {
                        order_id: e.order_id,
                        items: e.items.clone(),
                    }),
                ],
                RestaurantEvent::FoodPrepared(e) => vec![
                    RestaurantCommand::DeliverOrder(DeliverOrderCommand {
                        order_id: e.order_id,
                        delivery_address: e.delivery_address.clone(),
                    }),
                ],
                RestaurantEvent::OrderDelivered(_) => vec![],
                _ => vec![],
            }),
            _phantom: PhantomData,
        }
    }
}
```

The `react` function is pure: given an event, it produces commands without I/O or state mutation.
This enables testing saga logic without infrastructure and composing multiple sagas.

### EventSourcedOrchestratingAggregate: recursive command processing

For multi-aggregate workflows, an orchestrating aggregate combines Decider and Saga to recursively process commands until quiescence:

```rust
pub trait VersionConflict {
    fn is_version_conflict(&self) -> bool;
}

const MAX_ATTEMPTS: u32 = 5;

pub struct EventSourcedOrchestratingAggregate<C, S, E, Repository, Decider, Saga, Version, Error> {
    repository: Repository,
    decider: Decider,
    saga: Saga,
    _phantom: PhantomData<(C, S, E, Version, Error)>,
}

impl<C, S, E, Repository, Version, Error>
    EventSourcedOrchestratingAggregate<
        C,
        S,
        E,
        Repository,
        Decider<C, S, E, Error>,
        Saga<E, C>,
        Version,
        Error,
    >
where
    Repository: EventRepository<C, E, Version, Error>,
    C: Clone,
    Error: VersionConflict,
{
    pub async fn handle(&self, command: &C) -> Result<Vec<(E, Version)>, Error> {
        let mut all_events = Vec::new();
        let mut commands_to_process = vec![command.clone()];

        while let Some(cmd) = commands_to_process.pop() {
            let saved = self.decide_and_append(&cmd).await?;

            // React to events with saga to produce new commands
            for (event, _) in &saved {
                commands_to_process.extend((self.saga.react)(event));
            }
            all_events.extend(saved);
        }

        Ok(all_events)
    }

    async fn decide_and_append(&self, cmd: &C) -> Result<Vec<(E, Version)>, Error> {
        let mut attempt = 1;
        loop {
            // 1. Fetch events, reconstruct state and keep the last version
            let mut expected = None;
            let mut state = (self.decider.initial_state)();
            for (event, version) in self.repository.fetch_events(cmd).await? {
                state = (self.decider.evolve)(state, &event);
                expected = Some(version);
            }

            // 2. Decide new events from command
            let new_events = (self.decider.decide)(cmd, &state)?;

            // 3. Append only if nothing was added since step 1, else decide again
            match self.repository.append(cmd, expected, new_events).await {
                Err(e) if e.is_version_conflict() && attempt < MAX_ATTEMPTS => attempt += 1,
                result => return result,
            }
        }
    }
}
```

The retry sits inside the loop because the caller cannot do it: calling `handle` again would decide commands that are already saved a second time.
An error or a crash in the middle still leaves saved events whose reactions never ran, so this loop is not a durable workflow.
Where a reaction must not be lost, drive it from the stored events with a process manager (`preferences-event-sourcing`).

fmodel-rust's aggregate of the same name works differently: it computes the events of the whole chain in memory and hands them to one `save`, which a repository can make a single transaction, but as in its simple aggregate the fetched versions do not reach that save.

An orchestrating aggregate enables:
- Pure domain logic (Decider and Saga are both effect-free)
- Recursive workflow coordination (saga reactions spawn new commands)
- Testability (mock repository, test command → event → command chains)
- Composability (combine multiple sagas by merging their reactions)

The orchestrating aggregate processes commands until the saga produces no new reactions, achieving workflow quiescence.
See `preferences-event-sourcing` for the theoretical foundations of sagas as process managers.

### State machine for saga coordinator (stateful alternative)

The pure Saga pattern above is stateless.
For workflows requiring state tracking across steps (compensation data, step history), use a stateful coordinator:

```rust
#[derive(Debug, Clone)]
pub enum SagaState {
    Created,
    ProcessingStep(StepId),
    Compensating(StepId),
    Completed,
    Failed,
}

pub struct SagaCoordinator<C> {
    saga_id: SagaId,
    state: SagaState,
    context: C,
    completed_steps: Vec<StepId>,
}

impl<C> SagaCoordinator<C> {
    pub fn transition(
        &mut self,
        event: SagaEvent,
    ) -> Result<Vec<SagaCommand>, SagaError> {
        match (&self.state, event) {
            (SagaState::Created, SagaEvent::Started) => {
                self.state = SagaState::ProcessingStep(StepId(0));
                Ok(vec![SagaCommand::ExecuteStep(StepId(0))])
            }
            (SagaState::ProcessingStep(step), SagaEvent::StepCompleted(completed_step))
                if step == &completed_step =>
            {
                self.completed_steps.push(completed_step);
                let next_step = StepId(completed_step.0 + 1);
                if self.has_more_steps(next_step) {
                    self.state = SagaState::ProcessingStep(next_step);
                    Ok(vec![SagaCommand::ExecuteStep(next_step)])
                } else {
                    self.state = SagaState::Completed;
                    Ok(vec![])
                }
            }
            (SagaState::ProcessingStep(_), SagaEvent::StepFailed(failed_step)) => {
                self.state = SagaState::Compensating(failed_step);
                let compensation_commands = self
                    .completed_steps
                    .iter()
                    .rev()
                    .map(|step| SagaCommand::CompensateStep(*step))
                    .collect();
                Ok(compensation_commands)
            }
            _ => Err(SagaError::InvalidTransition),
        }
    }
}
```

This stateful coordinator maintains compensation history but loses the purity of the Saga pattern.
Prefer the pure Saga when compensation doesn't require step-specific data.

### Command and compensation types

```rust
pub enum SagaCommand {
    ExecuteStep(StepId),
    CompensateStep(StepId),
}

pub trait SagaStep {
    type Context;
    type Output;
    type CompensationData;

    async fn execute(
        &self,
        context: &Self::Context,
    ) -> Result<(Self::Output, Self::CompensationData), StepError>;

    async fn compensate(
        &self,
        context: &Self::Context,
        data: Self::CompensationData,
    ) -> Result<(), CompensationError>;
}
```

### Error handling: compensate vs retry

```rust
pub enum StepError {
    Transient(String),      // Retry
    Permanent(String),      // Compensate
    ValidationError(String), // Fail fast, no compensation needed
}

impl StepError {
    pub fn should_retry(&self) -> bool {
        matches!(self, StepError::Transient(_))
    }

    pub fn requires_compensation(&self) -> bool {
        matches!(self, StepError::Permanent(_))
    }
}
```

Transient errors (network timeout, temporary unavailability) warrant retry with exponential backoff.
Permanent errors (business rule violation, insufficient funds) require immediate compensation.
Validation errors indicate programmer error—fail fast without compensation.

### Integration with tokio channels

```rust
pub struct SagaExecutor {
    command_tx: mpsc::Sender<SagaCommand>,
    event_tx: mpsc::Sender<SagaEvent>,
}

impl SagaExecutor {
    pub async fn run(
        mut command_rx: mpsc::Receiver<SagaCommand>,
        event_tx: mpsc::Sender<SagaEvent>,
    ) {
        while let Some(command) = command_rx.recv().await {
            match command {
                SagaCommand::ExecuteStep(step_id) => {
                    let result = execute_step(step_id).await;
                    let event = match result {
                        Ok(_) => SagaEvent::StepCompleted(step_id),
                        Err(_) => SagaEvent::StepFailed(step_id),
                    };
                    event_tx.send(event).await.ok();
                }
                SagaCommand::CompensateStep(step_id) => {
                    compensate_step(step_id).await.ok();
                }
            }
        }
    }
}
```

Keep saga coordinator focused on workflow state—delegate actual work to step implementations.

## Transactional outbox pattern

The outbox pattern ensures atomic writes to database and message queue.
Write events to an outbox table in the same transaction as domain state changes, then publish asynchronously.

### Outbox table schema

```sql
CREATE TABLE outbox (
    id UUID PRIMARY KEY,
    aggregate_id UUID NOT NULL,
    event_type VARCHAR(255) NOT NULL,
    payload JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at TIMESTAMPTZ
);

CREATE INDEX idx_outbox_unprocessed ON outbox (created_at)
WHERE processed_at IS NULL;
```

### Within-transaction event capture

```rust
pub async fn process_order(
    tx: &mut Transaction<'_, Postgres>,
    order: Order,
) -> Result<OrderId, ProcessError> {
    // 1. Persist domain state
    sqlx::query!(
        "INSERT INTO orders (id, customer_id, total) VALUES ($1, $2, $3)",
        order.id.as_uuid(),
        order.customer_id.as_uuid(),
        order.total.amount(),
    )
    .execute(&mut **tx)
    .await?;

    // 2. Write event to outbox in same transaction
    let event = OrderPlaced {
        order_id: order.id,
        customer_id: order.customer_id,
        items: order.items.clone(),
    };

    sqlx::query!(
        "INSERT INTO outbox (id, aggregate_id, event_type, payload)
         VALUES ($1, $2, $3, $4)",
        Uuid::new_v4(),
        order.id.as_uuid(),
        "OrderPlaced",
        serde_json::to_value(&event)?,
    )
    .execute(&mut **tx)
    .await?;

    Ok(order.id)
}
```

If the transaction fails, neither domain state nor event is written.
If it succeeds, both are written atomically.

### Outbox processor using tokio interval

```rust
pub struct OutboxProcessor {
    db_pool: PgPool,
    message_bus: Arc<dyn MessageBus>,
    interval: Duration,
}

impl OutboxProcessor {
    pub async fn run(self) {
        let mut interval = tokio::time::interval(self.interval);

        loop {
            interval.tick().await;

            if let Err(e) = self.process_batch().await {
                tracing::error!("Outbox processing failed: {}", e);
            }
        }
    }

    async fn process_batch(&self) -> Result<(), ProcessError> {
        let mut tx = self.db_pool.begin().await?;

        let events = sqlx::query!(
            "SELECT id, event_type, payload FROM outbox
             WHERE processed_at IS NULL
             ORDER BY created_at
             LIMIT 100
             FOR UPDATE SKIP LOCKED"
        )
        .fetch_all(&mut *tx)
        .await?;

        for event in events {
            self.message_bus
                .publish(&event.event_type, &event.payload)
                .await?;

            sqlx::query!(
                "UPDATE outbox SET processed_at = NOW() WHERE id = $1",
                event.id
            )
            .execute(&mut *tx)
            .await?;
        }

        tx.commit().await?;
        Ok(())
    }
}
```

`FOR UPDATE SKIP LOCKED` enables multiple processor instances without contention.

### At-least-once delivery semantics

Outbox processor provides at-least-once delivery: events may be published multiple times if processor crashes between publish and marking processed.
Message consumers must be idempotent (see Idempotency Key Pattern above).

Exactly-once is theoretically impossible in distributed systems.
At-least-once with idempotent consumers is the practical solution.

## Event sourcing integration

Event sourcing stores all state changes as an immutable event log.
Current state is derived by replaying events from the beginning.

For comprehensive event sourcing patterns, Hoffman's laws, and theoretical foundations, see `preferences-event-sourcing`.
This section provides Rust-specific implementation guidance.

### When to use event sourcing in Rust

Consider event sourcing when:
- Audit trail is a hard requirement (financial, medical, legal domains)
- Time-travel queries are valuable (debug past states, analytical projections)
- Event-driven architecture already exists

Avoid event sourcing when:
- Simple CRUD suffices (most applications)
- Schema evolution is uncertain (event versioning is hard)
- Team lacks distributed systems expertise

Cross-reference `./11-concurrency.md` actor patterns for stateful event processing.

### Event store trait abstraction

```rust
#[async_trait]
pub trait EventStore {
    async fn append_events(
        &self,
        stream_id: &StreamId,
        expected_version: Version,
        events: Vec<DomainEvent>,
    ) -> Result<Version, AppendError>;

    async fn read_events(
        &self,
        stream_id: &StreamId,
        from_version: Version,
    ) -> Result<Vec<DomainEvent>, ReadError>;

    async fn subscribe(
        &self,
        subscription_id: &str,
        handler: Box<dyn EventHandler>,
    ) -> Result<(), SubscribeError>;
}

#[derive(Debug, Clone, Copy)]
pub struct Version(usize);

pub enum AppendError {
    ConcurrencyConflict { expected: Version, actual: Version },
    StreamNotFound,
    SerializationError(String),
}
```

Optimistic concurrency via `expected_version` prevents lost updates.
If append fails due to version mismatch, read latest events and retry command.

### Projection patterns

Projections are derived views of event streams, optimized for reads.

```rust
#[async_trait]
pub trait Projection {
    type Event;
    type State;

    async fn apply(
        &self,
        state: Self::State,
        event: &Self::Event,
    ) -> Result<Self::State, ProjectionError>;

    async fn load_state(&self, stream_id: &StreamId) -> Result<Self::State, LoadError>;

    async fn save_state(
        &self,
        stream_id: &StreamId,
        state: &Self::State,
    ) -> Result<(), SaveError>;
}

pub struct ProjectionRunner<P: Projection> {
    projection: P,
    event_store: Arc<dyn EventStore>,
}

impl<P: Projection> ProjectionRunner<P> {
    pub async fn rebuild(&self, stream_id: &StreamId) -> Result<(), RebuildError> {
        let events = self.event_store.read_events(stream_id, Version(0)).await?;

        let state = events
            .iter()
            .try_fold(P::State::default(), |state, event| {
                self.projection.apply(state, event)
            })
            .await?;

        self.projection.save_state(stream_id, &state).await?;
        Ok(())
    }
}
```

Projections can be rebuilt from scratch if corrupted or schema changes.
Keep projection logic pure—no side effects, just state transformations.

### Golem's hybrid approach

Golem uses event sourcing for durable execution (workflow coordination) but not for all application state.
Workers maintain in-memory state between invocations via snapshots + event replay.

This hybrid model is often more practical than full event sourcing:
- Event-source the coordination layer (workflows, sagas)
- Use traditional persistence for domain aggregates
- Reference `./11-concurrency.md` for worker/actor patterns

## Crate ecosystem

Brief overview of relevant crates for distributed systems in Rust.

### Async runtime and RPC

- **tokio**: async runtime, TCP/UDP, timers, channels
- **tonic**: gRPC client and server with generated Rust types from protobuf
- **tarpc**: alternative RPC framework with less boilerplate than gRPC

### Message brokers

- **rdkafka**: Kafka client (high-throughput event streaming)
- **lapin**: RabbitMQ/AMQP client (traditional message queue)
- **redis**: Redis client (pub/sub, streams, distributed locks)

### Database and persistence

- **sqlx**: async SQL with compile-time checked queries (transactional outbox)
- **sea-orm**: async ORM (less boilerplate than sqlx for CRUD)
- **redb**: embedded database (LSM tree, faster than SQLite for some workloads)

### Event sourcing

Rust event sourcing ecosystem is immature compared to JVM (Akka, Axon).
Most production systems build custom event stores on top of Postgres.

**Pattern references for study** (not recommended as dependencies):

- **cqrs-es**: lightweight framework with Aggregate trait, command/event separation, optimistic concurrency.
  Good reference for understanding the trait-based approach to aggregates.
  Supported persistence: PostgreSQL, MySQL, DynamoDB.

- **esrs** (event_sourcing.rs): pure sync aggregates without async runtime dependency.
  Demonstrates upcaster patterns for event schema migration.
  Useful for understanding how to version events in Rust's type system.

- **sqlite-es**: SQLite-backed event store with simple schema.
  Good reference for the minimal event store table structure.

- **kameo_es**: actor-based event sourcing using kameo actors.
  Demonstrates integration between actor supervision and event persistence.
  Alpha quality but illustrates actor + ES composition.

**Choosing framework vs custom implementation**:

Prefer custom implementation when:
- You need full control over event serialization and versioning
- Your aggregate patterns don't fit the framework's Aggregate trait
- You're using an event store not supported by existing crates
- You need to integrate with existing persistence infrastructure

Consider framework adoption when:
- You already run on the framework, or its patterns match yours closely enough to accept the dependency
- Your team is new to event sourcing and needs structural guidance
- The framework's supported persistence matches your infrastructure
- You're building a prototype to validate ES for your domain

**Minimal event store schema** (PostgreSQL example):

```sql
CREATE TABLE events (
    id UUID PRIMARY KEY,
    stream_id UUID NOT NULL,
    version BIGINT NOT NULL,
    event_type VARCHAR(255) NOT NULL,
    payload JSONB NOT NULL,
    metadata JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (stream_id, version)
);

CREATE INDEX idx_events_stream ON events (stream_id, version);
```

The `(stream_id, version)` unique constraint enforces optimistic concurrency, provided the new version is counted from the one the decision read.
Append with `INSERT ... WHERE NOT EXISTS (SELECT 1 FROM events WHERE stream_id = $1 AND version >= $2)`, where `$2` is that version plus one.
A conflict then arrives in two forms, and both mean "decide again": no row is inserted when the other command had already committed, and the unique constraint is violated when the two transactions overlap.

Cross-reference `preferences-event-sourcing` for event schema evolution patterns (upcasting, versioning).

## Testing distributed patterns

Distributed systems are hard to test because real networks are unreliable and timing is nondeterministic.

### Deterministic simulation approach

Use sans-IO pattern (see `./05-testing.md`) to separate protocol logic from I/O.
Drive protocol with synthetic events in controlled order.

```rust
pub struct SagaCoordinator<C> {
    // No tokio channels, no async
    saga_id: SagaId,
    state: SagaState,
    context: C,
}

impl<C> SagaCoordinator<C> {
    // Pure state transition function
    pub fn handle_event(&mut self, event: SagaEvent) -> Vec<SagaCommand> {
        // Deterministic logic
    }
}

#[test]
fn saga_compensates_on_step_failure() {
    let mut saga = SagaCoordinator::new(saga_id, context);

    saga.handle_event(SagaEvent::Started);
    saga.handle_event(SagaEvent::StepCompleted(StepId(0)));

    let commands = saga.handle_event(SagaEvent::StepFailed(StepId(1)));

    assert_eq!(commands, vec![
        SagaCommand::CompensateStep(StepId(0)),
    ]);
}
```

No flaky timeouts, no race conditions, no network dependencies.

### Property testing for distributed invariants

Use `proptest` or `quickcheck` to verify invariants hold across arbitrary event sequences.

```rust
use proptest::prelude::*;

proptest! {
    #[test]
    fn finished_saga_issues_no_commands(events: Vec<SagaEvent>) {
        let mut saga = SagaCoordinator::new(saga_id, context);

        for event in events {
            let finished = matches!(saga.state, SagaState::Completed | SagaState::Failed);
            let commands = saga.handle_event(event);

            // Invariant: a saga that is Completed or Failed issues no further commands
            assert!(!finished || commands.is_empty());
        }
    }
}
```

Property tests find edge cases that manual tests miss.

### Failure injection patterns

For integration tests with real I/O, inject failures to verify resilience.

```rust
pub struct FlakyMessageBus {
    inner: Arc<dyn MessageBus>,
    failure_rate: f64,
}

#[async_trait]
impl MessageBus for FlakyMessageBus {
    async fn publish(&self, topic: &str, payload: &[u8]) -> Result<(), PublishError> {
        if rand::random::<f64>() < self.failure_rate {
            return Err(PublishError::NetworkTimeout);
        }
        self.inner.publish(topic, payload).await
    }
}
```

Test that retry logic, circuit breakers, and compensations work under realistic failure scenarios.

### Integration test strategies

Integration tests for distributed systems should:
- Use testcontainers for databases, message brokers, etc. (ephemeral, isolated)
- Run against local network only (CI environments are flaky enough)
- Use liberal timeouts (10s+) to avoid race conditions
- Clean up state between tests (truncate tables, delete topics)

```rust
#[tokio::test]
async fn outbox_processor_publishes_events() {
    let container = testcontainers::clients::Cli::default()
        .run(Postgres::default());

    let db_url = format!("postgres://postgres@localhost:{}", container.get_host_port(5432));
    let pool = PgPool::connect(&db_url).await.unwrap();

    // Run schema migrations
    sqlx::migrate!().run(&pool).await.unwrap();

    // Test outbox processor
    let processor = OutboxProcessor::new(pool.clone(), mock_bus);

    // Insert event into outbox
    insert_test_event(&pool).await;

    // Run one batch
    processor.process_batch().await.unwrap();

    // Assert event was published
    assert_eq!(mock_bus.published_events().len(), 1);
}
```

Keep integration tests focused on critical paths—unit tests cover edge cases.

## See also

- `preferences-event-sourcing` (comprehensive event sourcing patterns, Hoffman's laws, CQRS)
- `preferences-distributed-systems` (universal decision framework and theory)
- `./11-concurrency.md` (local concurrency patterns, actors, workers)
- `./01-functional-domain-modeling.md` (aggregates, state machines, domain events)
- `./04-api-design.md` (command/event patterns, API versioning)
- `./05-testing.md` (sans-IO testing, property testing, integration tests)
- `./02-error-handling.md` (Result types, error design for distributed contexts)
