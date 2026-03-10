# Ticket-Chain-Market

A Clarity smart contract for an event ticketing platform with royalty distribution, deployed on the Stacks blockchain. It supports primary ticket sales, a resale marketplace with anti-scalping price caps, royalty distribution to event organizers on secondary sales, ticket gifting, on-chain check-in validation, and refunds for cancelled events.

---

## Table of Contents

- [Overview](#overview)
- [Constants](#constants)
- [Error Codes](#error-codes)
- [Data Structures](#data-structures)
- [Read-Only Functions](#read-only-functions)
- [Public Functions](#public-functions)
  - [Event Management](#event-management)
  - [Primary Ticket Purchase](#primary-ticket-purchase)
  - [Resale Marketplace](#resale-marketplace)
  - [Ticket Transfer](#ticket-transfer)
  - [Ticket Validation and Check-in](#ticket-validation-and-check-in)
  - [Refunds](#refunds)
  - [Revenue Withdrawal](#revenue-withdrawal)
  - [Admin](#admin)
- [Fee and Royalty Model](#fee-and-royalty-model)
- [Access Control](#access-control)
- [Deployment Notes](#deployment-notes)

---

## Overview

Ticket-Chain-Market enables event organizers to create on-chain ticketing events with configurable supply, pricing, royalty rates, and time windows. Buyers can purchase tickets directly or on the resale market. The contract enforces a resale price cap to prevent scalping, automatically distributes platform fees and organizer royalties on every secondary sale, and allows organizers to withdraw accumulated revenue at any time.

---

## Constants

| Constant | Value | Description |
|---|---|---|
| `PLATFORM-FEE-BPS` | 250 | Platform fee in basis points (2.5%) |
| `MAX-ROYALTY-BPS` | 3000 | Maximum organizer royalty on resales (30%) |
| `MAX-TICKETS-PER-EVENT` | 10000 | Hard cap on total event supply |
| `MAX-TICKETS-PER-BUYER` | 20 | Maximum tickets one address can hold per event |
| `MAX-RESALE-PRICE-MULTIPLIER` | 500 | Resale price cap as a percentage of the original price (5x) |
| `BPS-DENOMINATOR` | 10000 | Basis point denominator used in fee calculations |
| `MIN-TICKET-PRICE` | 1000000 | Minimum ticket price in microSTX (1 STX) |

---

## Error Codes

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | u100 | Caller does not have permission for this action |
| `ERR-EVENT-NOT-FOUND` | u101 | No event exists with the given ID |
| `ERR-TICKET-NOT-FOUND` | u102 | No ticket exists with the given ID |
| `ERR-EVENT-SOLD-OUT` | u103 | All tickets for the event have been sold |
| `ERR-EVENT-CANCELLED` | u105 | The event has been cancelled |
| `ERR-INVALID-ROYALTY` | u107 | Royalty BPS exceeds the allowed maximum |
| `ERR-INVALID-PRICE` | u108 | Price is below the minimum or otherwise invalid |
| `ERR-TICKET-ALREADY-USED` | u109 | Ticket has already been checked in or consumed |
| `ERR-NOT-TICKET-OWNER` | u110 | Caller does not own this ticket |
| `ERR-TICKET-NOT-FOR-SALE` | u111 | Ticket does not have an active resale listing |
| `ERR-EVENT-NOT-ACTIVE` | u113 | Event is inactive or has not yet started |
| `ERR-MAX-TICKETS-EXCEEDED` | u114 | Purchase would exceed the per-buyer ticket limit |
| `ERR-EVENT-ALREADY-STARTED` | u115 | Operation not permitted after the event start block |
| `ERR-INVALID-INPUT` | u116 | A required parameter is missing or out of range |
| `ERR-REFUND-NOT-ELIGIBLE` | u117 | Ticket does not qualify for a refund |
| `ERR-LISTING-NOT-FOUND` | u118 | No resale listing found for this ticket |
| `ERR-PRICE-EXCEEDS-CAP` | u119 | Resale asking price exceeds the allowed price cap |
| `ERR-SELF-TRANSFER` | u120 | Buyer and seller are the same principal |
| `ERR-EVENT-ENDED` | u121 | The event end block has passed |
| `ERR-WITHDRAW-FAILED` | u122 | Revenue balance is zero or transfer failed |
| `ERR-TICKET-ALREADY-LISTED` | u123 | Ticket is already listed on the resale market |

---

## Data Structures

### `events` map

Keyed by `event-id`.

| Field | Type | Description |
|---|---|---|
| `organizer` | principal | Address that created the event |
| `name` | string-ascii 100 | Human-readable event name |
| `ticket-price` | uint | Primary sale price in microSTX |
| `total-supply` | uint | Total number of tickets available |
| `tickets-sold` | uint | Number of tickets sold so far |
| `royalty-bps` | uint | Organizer royalty rate on resales (BPS) |
| `start-block` | uint | Stacks block height at which ticket sales begin |
| `end-block` | uint | Stacks block height after which no activity is permitted |
| `is-active` | bool | Whether the event is currently active |
| `is-cancelled` | bool | Whether the event has been cancelled |
| `revenue-balance` | uint | Accumulated organizer revenue in microSTX |
| `ticket-tier` | string-ascii 50 | Tier label applied to all tickets for this event |

### `tickets` map

Keyed by `ticket-id`.

| Field | Type | Description |
|---|---|---|
| `event-id` | uint | The event this ticket belongs to |
| `owner` | principal | Current owner of the ticket |
| `original-buyer` | principal | Address that purchased the ticket in the primary sale |
| `purchase-price` | uint | Price paid at primary sale (used for refund calculation) |
| `is-used` | bool | Whether the ticket has been validated/checked in |
| `is-listed` | bool | Whether the ticket is currently listed for resale |
| `tier` | string-ascii 50 | Tier label inherited from the event |

### `resale-listings` map

Keyed by `ticket-id`.

| Field | Type | Description |
|---|---|---|
| `seller` | principal | Address listing the ticket |
| `asking-price` | uint | Requested resale price in microSTX |
| `listed-at` | uint | Block height at which the listing was created |

### `buyer-ticket-count` map

Keyed by `{ event-id, buyer }`. Tracks how many tickets a given address holds for each event to enforce `MAX-TICKETS-PER-BUYER`.

### `ticket-checkin-log` map

Keyed by `ticket-id`. Records when and by whom a ticket was validated.

| Field | Type | Description |
|---|---|---|
| `checked-in-at` | uint | Block height of check-in |
| `checked-in-by` | principal | Address that called `validate-ticket` |

---

## Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-event` | `event-id uint` | Optional event record |
| `get-ticket` | `ticket-id uint` | Optional ticket record |
| `get-resale-listing` | `ticket-id uint` | Optional listing record |
| `get-buyer-ticket-count` | `event-id uint`, `buyer principal` | uint |
| `get-checkin-log` | `ticket-id uint` | Optional check-in record |
| `get-platform-revenue` | — | uint (accumulated platform fees) |
| `get-next-event-id` | — | uint |
| `get-next-ticket-id` | — | uint |
| `is-ticket-owner` | `ticket-id uint`, `who principal` | bool |
| `calculate-royalty` | `sale-price uint`, `royalty-bps uint` | uint |
| `calculate-platform-fee` | `amount uint` | uint |
| `get-event-tickets-available` | `event-id uint` | uint |

---

## Public Functions

### Event Management

#### `create-event`

Creates a new event and returns its `event-id`.

```
(create-event
  name         (string-ascii 100)
  ticket-price uint
  total-supply uint
  royalty-bps  uint
  start-block  uint
  end-block    uint
  ticket-tier  (string-ascii 50)
)
```

Validations: name and tier must be non-empty; price must meet `MIN-TICKET-PRICE`; supply must be between 1 and `MAX-TICKETS-PER-EVENT`; royalty must not exceed `MAX-ROYALTY-BPS`; `end-block` must be greater than `start-block`; `start-block` must be greater than or equal to the current block height.

---

#### `cancel-event`

Cancels an event before it starts. Only the organizer may call this, and only if the event has not yet reached its `start-block`.

```
(cancel-event event-id uint)
```

---

#### `update-event-status`

Allows the organizer to toggle the `is-active` flag on a non-cancelled event.

```
(update-event-status event-id uint is-active bool)
```

---

### Primary Ticket Purchase

#### `purchase-ticket`

Purchases a single ticket for an active, ongoing event. The caller pays the `ticket-price` in STX. Platform fee is deducted and the remainder is credited to the organizer's `revenue-balance`.

```
(purchase-ticket event-id uint)
```

Returns the new `ticket-id`.

---

#### `purchase-multiple-tickets`

Purchases between 1 and 10 tickets in a single transaction. All tickets are minted at the same tier and price. Returns a list of ten elements where unused slots contain `u0`.

```
(purchase-multiple-tickets event-id uint quantity uint)
```

---

### Resale Marketplace

#### `list-ticket-for-resale`

Lists an owned, unused, and unlisted ticket for resale at a specified price. The asking price must be at least `MIN-TICKET-PRICE` and must not exceed `ticket-price * 5` (the anti-scalping cap).

```
(list-ticket-for-resale ticket-id uint asking-price uint)
```

---

#### `cancel-resale-listing`

Removes an active resale listing. Only the current ticket owner and original listing seller may call this.

```
(cancel-resale-listing ticket-id uint)
```

---

#### `buy-resale-ticket`

Purchases a listed ticket from the resale market. The buyer pays the `asking-price`. Fees are distributed as follows: the platform receives 2.5%, the organizer receives the configured royalty, and the seller receives the remainder. Ownership is transferred to the buyer immediately.

```
(buy-resale-ticket ticket-id uint)
```

---

### Ticket Transfer

#### `transfer-ticket`

Gifts an unused, unlisted ticket to another address at no cost. Self-transfer is not permitted.

```
(transfer-ticket ticket-id uint recipient principal)
```

---

### Ticket Validation and Check-in

#### `validate-ticket`

Marks a ticket as used and records the check-in block and caller. Only the event organizer or the contract owner may call this. The event must have reached its `start-block`.

```
(validate-ticket ticket-id uint)
```

---

### Refunds

#### `claim-refund`

Allows the ticket owner to reclaim the `purchase-price` for a ticket belonging to a cancelled event. The ticket is marked as used to prevent double claims.

```
(claim-refund ticket-id uint)
```

Returns the refunded amount in microSTX.

---

### Revenue Withdrawal

#### `withdraw-event-revenue`

Transfers the organizer's accumulated `revenue-balance` for a given event to their address. Can be called at any time as long as the balance is greater than zero.

```
(withdraw-event-revenue event-id uint)
```

---

#### `withdraw-platform-revenue`

Transfers all accumulated platform fees to the `CONTRACT-OWNER` address. Only the contract owner may call this.

```
(withdraw-platform-revenue)
```

---

### Admin

#### `admin-cancel-event`

Allows the contract owner to cancel any event regardless of its state or organizer. Used for emergency intervention.

```
(admin-cancel-event event-id uint)
```

---

## Fee and Royalty Model

All fee calculations use basis points (BPS) with a denominator of 10,000.

**Primary sale distribution:**

```
Platform fee  = ticket-price * 250 / 10000  (2.5%)
Organizer cut = ticket-price - platform fee
```

**Resale distribution:**

```
Platform fee  = sale-price * 250 / 10000
Royalty       = sale-price * royalty-bps / 10000
Seller payout = sale-price - platform fee - royalty
```

The organizer royalty is added to the event's `revenue-balance` and must be withdrawn via `withdraw-event-revenue`.

---

## Access Control

| Role | Capabilities |
|---|---|
| Contract Owner | Withdraw platform revenue, admin-cancel any event, validate tickets |
| Event Organizer | Cancel own event (before start), toggle active status, validate tickets, withdraw event revenue |
| Ticket Owner | Purchase, list for resale, cancel listing, transfer, claim refund |
| Any Principal | Read-only queries, purchase tickets, buy resale tickets |

---