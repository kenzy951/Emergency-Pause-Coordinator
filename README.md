# Emergency Pause Coordinator

A robust circuit breaker system for Stacks blockchain protocols that provides emergency pause functionality with granular access control and comprehensive event logging.

## Overview

The Emergency Pause Coordinator is a Clarity smart contract that implements a circuit breaker pattern for DeFi protocols and blockchain applications. It allows designated operators to pause critical operations during emergencies while maintaining detailed audit trails.

## Features

- **Multi-Circuit Support**: Create and manage multiple independent circuit breakers
- **Role-Based Access Control**: Guardian and operator-level permissions
- **Cooldown Periods**: Configurable cooldown between pause/resume cycles
- **Event Logging**: Comprehensive audit trail of all circuit operations
- **Operator Management**: Add/remove authorized operators dynamically
- **Configurable Thresholds**: Customizable trigger thresholds per circuit

## Contract Architecture

### Constants

- **Guardian**: The contract deployer with ultimate authority
- **Error Codes**: Comprehensive error handling (u400-u412)

### Data Structures

#### Circuit Breakers
Each circuit contains:
- `circuit-name`: Identifier string (max 50 chars)
- `is-paused`: Current pause state
- `trigger-threshold`: Activation threshold
- `cooldown-blocks`: Minimum blocks between operations
- `operator-list`: Authorized operators (max 50)
- `last-pause-block`: Last pause timestamp
- `creation-block`: Creation timestamp

#### Pause Events
Event log entries include:
- `circuit-id`: Associated circuit
- `triggered-by`: Principal who triggered the event
- `event-type`: Operation type
- `event-block`: Block height of event

## Functions

### Public Functions

#### System Management

**`initialize-system`**
```clarity
(initialize-system)
```
Initializes the contract. Can only be called once by the guardian.

**`create-circuit`**
```clarity
(create-circuit 
  (circuit-name (string-ascii 50))
  (trigger-threshold uint)
  (cooldown-blocks uint)
  (operator-list (list 50 principal)))
```
Creates a new circuit breaker with specified parameters.

#### Circuit Operations

**`engage-pause`**
```clarity
(engage-pause (circuit-id uint))
```
Pauses a circuit. Must be called by an authorized operator. Circuit must not already be paused.

**`release-pause`**
```clarity
(release-pause (circuit-id uint))
```
Resumes a paused circuit. Must be called by an authorized operator after cooldown period has elapsed.

#### Guardian Functions

**`add-operator`**
```clarity
(add-operator (circuit-id uint) (new-operator principal))
```
Adds a new operator to a circuit's authorized list. Guardian only.

**`remove-operator`** ⭐ NEW
```clarity
(remove-operator (circuit-id uint) (operator-to-remove principal))
```
Removes an operator from a circuit's authorized list. Guardian only.

**`update-threshold`**
```clarity
(update-threshold (circuit-id uint) (new-threshold uint))
```
Updates the trigger threshold for a circuit. Guardian only.

**`update-cooldown`** ⭐ NEW
```clarity
(update-cooldown (circuit-id uint) (new-cooldown uint))
```
Updates the cooldown period for a circuit. Guardian only.

### Read-Only Functions

**`get-circuit-status`**
```clarity
(get-circuit-status (circuit-id uint))
```
Returns complete circuit information.

**`is-circuit-paused`**
```clarity
(is-circuit-paused (circuit-id uint))
```
Returns boolean indicating if circuit is paused.

**`get-event`**
```clarity
(get-event (event-id uint))
```
Returns details of a specific event.

**`get-recent-events`** ⭐ NEW
```clarity
(get-recent-events (limit uint))
```
Returns metadata for the most recent events (max 20). Returns total event count, start ID, and limit. Use with `get-event` to fetch individual events.

**`get-total-events`**
```clarity
(get-total-events)
```
Returns total number of logged events.

**`get-total-circuits`**
```clarity
(get-total-circuits)
```
Returns total number of created circuits.

## Usage Examples

### Initial Setup

```clarity
;; Deploy contract (guardian = deployer)
;; Initialize the system
(contract-call? .emergency-pause initialize-system)
```

### Creating a Circuit

```clarity
;; Create a circuit for a DeFi pool
(contract-call? .emergency-pause create-circuit
  "defi-pool-1"
  u1000000  ;; threshold
  u144      ;; cooldown: ~1 day
  (list 'SP1OPERATOR1 'SP2OPERATOR2))
```

### Emergency Pause

```clarity
;; Operator pauses circuit
(contract-call? .emergency-pause engage-pause u1)
```

### Resume Operations

```clarity
;; After cooldown period
(contract-call? .emergency-pause release-pause u1)
```

### Managing Operators

```clarity
;; Guardian adds new operator
(contract-call? .emergency-pause add-operator u1 'SP3NEWOPERATOR)

;; Guardian removes operator
(contract-call? .emergency-pause remove-operator u1 'SP1OPERATOR1)
```

### Querying Events

```clarity
;; Get metadata for recent events
(contract-call? .emergency-pause get-recent-events u10)

;; Then fetch individual events
(contract-call? .emergency-pause get-event u1)
(contract-call? .emergency-pause get-event u2)

;; Check circuit status
(contract-call? .emergency-pause get-circuit-status u1)
```

## Event Types

- `created`: Circuit creation
- `paused`: Circuit engaged
- `resumed`: Circuit released
- `operator-added`: Operator authorization granted
- `operator-removed`: Operator authorization revoked
- `threshold-updated`: Threshold parameter changed
- `cooldown-updated`: Cooldown parameter changed

## Security Considerations

1. **Guardian Authority**: The guardian (contract deployer) has ultimate control
2. **Operator Trust**: Operators can pause circuits without guardian approval
3. **Cooldown Enforcement**: Prevents rapid pause/resume cycling
4. **Immutable Guardian**: Guardian address cannot be changed after deployment
5. **Event Logging**: All operations create immutable audit trail

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u400 | err-guardian-only | Only guardian can perform this action |
| u401 | err-already-initialized | System already initialized |
| u402 | err-not-initialized | System not initialized |
| u403 | err-circuit-open | Circuit already paused |
| u404 | err-circuit-closed | Circuit not paused |
| u405 | err-invalid-operator | Invalid circuit ID |
| u406 | err-name-required | Circuit name required |
| u407 | err-threshold-invalid | Invalid threshold value |
| u408 | err-cooldown-invalid | Invalid cooldown value |
| u409 | err-not-authorized | Caller not authorized |
| u410 | err-trigger-failed | Event retrieval failed |
| u411 | err-operator-not-found | Operator not in list |
| u412 | err-invalid-limit | Invalid pagination limit |
| u413 | err-invalid-circuit | Circuit ID does not exist |

## Best Practices

1. **Cooldown Configuration**: Set cooldown periods appropriate to your protocol (144 blocks ≈ 24 hours)
2. **Operator Selection**: Only authorize trusted operators with incident response training
3. **Regular Audits**: Review event logs periodically
4. **Threshold Tuning**: Adjust thresholds based on protocol metrics
5. **Multi-Circuit Strategy**: Create separate circuits for different protocol components
6. **Monitoring**: Integrate circuit status into monitoring systems

## Integration Example

```clarity
;; In your protocol contract
(define-read-only (check-circuit-status)
  (unwrap-panic 
    (contract-call? .emergency-pause is-circuit-paused u1))
)

(define-public (critical-operation)
  (begin
    (asserts! 
      (not (check-circuit-status)) 
      err-circuit-paused)
    ;; ... proceed with operation
    (ok true)
  )
)
```

## Testing Checklist

- [ ] Initialize system as guardian
- [ ] Create circuit with valid parameters
- [ ] Engage pause as authorized operator
- [ ] Verify pause prevents early release
- [ ] Release pause after cooldown
- [ ] Add/remove operators
- [ ] Update thresholds and cooldowns
- [ ] Query events and circuit status
- [ ] Test unauthorized access scenarios
- [ ] Verify event logging

## License

This contract is provided as-is for educational and development purposes.

## Contributing

When extending this contract, consider:
- Gas optimization for large operator lists
- Batch operations for managing multiple circuits
- Emergency override mechanisms
- Integration hooks for external monitoring systems
