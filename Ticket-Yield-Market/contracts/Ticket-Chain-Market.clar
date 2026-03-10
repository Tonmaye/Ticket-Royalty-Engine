;; Ticket-Chain-Market.clar
;; Event Ticketing Platform with Royalty Distribution on Stacks

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE-BPS u250)
(define-constant MAX-ROYALTY-BPS u3000)
(define-constant MAX-TICKETS-PER-EVENT u10000)
(define-constant MAX-TICKETS-PER-BUYER u20)
(define-constant MAX-RESALE-PRICE-MULTIPLIER u500)
(define-constant BPS-DENOMINATOR u10000)
(define-constant MIN-TICKET-PRICE u1000000)

(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-EVENT-NOT-FOUND (err u101))
(define-constant ERR-TICKET-NOT-FOUND (err u102))
(define-constant ERR-EVENT-SOLD-OUT (err u103))
(define-constant ERR-EVENT-CANCELLED (err u105))
(define-constant ERR-INVALID-ROYALTY (err u107))
(define-constant ERR-INVALID-PRICE (err u108))
(define-constant ERR-TICKET-ALREADY-USED (err u109))
(define-constant ERR-NOT-TICKET-OWNER (err u110))
(define-constant ERR-TICKET-NOT-FOR-SALE (err u111))
(define-constant ERR-EVENT-NOT-ACTIVE (err u113))
(define-constant ERR-MAX-TICKETS-EXCEEDED (err u114))
(define-constant ERR-EVENT-ALREADY-STARTED (err u115))
(define-constant ERR-INVALID-INPUT (err u116))
(define-constant ERR-REFUND-NOT-ELIGIBLE (err u117))
(define-constant ERR-LISTING-NOT-FOUND (err u118))
(define-constant ERR-PRICE-EXCEEDS-CAP (err u119))
(define-constant ERR-SELF-TRANSFER (err u120))
(define-constant ERR-EVENT-ENDED (err u121))
(define-constant ERR-WITHDRAW-FAILED (err u122))
(define-constant ERR-TICKET-ALREADY-LISTED (err u123))

;; ============================================================
;; DATA MAPS & VARS
;; ============================================================

(define-data-var next-event-id uint u1)
(define-data-var next-ticket-id uint u1)
(define-data-var platform-revenue uint u0)

(define-map events
  { event-id: uint }
  {
    organizer:        principal,
    name:             (string-ascii 100),
    ticket-price:     uint,
    total-supply:     uint,
    tickets-sold:     uint,
    royalty-bps:      uint,
    start-block:      uint,
    end-block:        uint,
    is-active:        bool,
    is-cancelled:     bool,
    revenue-balance:  uint,
    ticket-tier:      (string-ascii 50)
  }
)

(define-map tickets
  { ticket-id: uint }
  {
    event-id:       uint,
    owner:          principal,
    original-buyer: principal,
    purchase-price: uint,
    is-used:        bool,
    is-listed:      bool,
    tier:           (string-ascii 50)
  }
)

(define-map resale-listings
  { ticket-id: uint }
  {
    seller:       principal,
    asking-price: uint,
    listed-at:    uint
  }
)

(define-map buyer-ticket-count
  { event-id: uint, buyer: principal }
  { count: uint }
)

(define-map ticket-checkin-log
  { ticket-id: uint }
  { checked-in-at: uint, checked-in-by: principal }
)

;; ============================================================
;; PRIVATE: ID VALIDATION HELPERS
;; ============================================================

(define-private (is-valid-event-id (event-id uint))
  (and (> event-id u0) (< event-id (var-get next-event-id)))
)

(define-private (is-valid-ticket-id (ticket-id uint))
  (and (> ticket-id u0) (< ticket-id (var-get next-ticket-id)))
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-event (event-id uint))
  (map-get? events { event-id: event-id })
)

(define-read-only (get-ticket (ticket-id uint))
  (map-get? tickets { ticket-id: ticket-id })
)

(define-read-only (get-resale-listing (ticket-id uint))
  (map-get? resale-listings { ticket-id: ticket-id })
)

(define-read-only (get-buyer-ticket-count (event-id uint) (buyer principal))
  (default-to u0 (get count (map-get? buyer-ticket-count { event-id: event-id, buyer: buyer })))
)

(define-read-only (get-checkin-log (ticket-id uint))
  (map-get? ticket-checkin-log { ticket-id: ticket-id })
)

(define-read-only (get-platform-revenue)
  (var-get platform-revenue)
)

(define-read-only (get-next-event-id)
  (var-get next-event-id)
)

(define-read-only (get-next-ticket-id)
  (var-get next-ticket-id)
)

(define-read-only (is-ticket-owner (ticket-id uint) (who principal))
  (match (map-get? tickets { ticket-id: ticket-id })
    ticket (is-eq (get owner ticket) who)
    false
  )
)

(define-read-only (calculate-royalty (sale-price uint) (royalty-bps uint))
  (/ (* sale-price royalty-bps) BPS-DENOMINATOR)
)

(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) BPS-DENOMINATOR)
)

(define-read-only (get-event-tickets-available (event-id uint))
  (match (map-get? events { event-id: event-id })
    event (- (get total-supply event) (get tickets-sold event))
    u0
  )
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (distribute-primary-sale (event-id uint) (price uint))
  (let (
    (platform-cut  (calculate-platform-fee price))
    (organizer-cut (- price platform-cut))
  )
    (var-set platform-revenue (+ (var-get platform-revenue) platform-cut))
    (match (map-get? events { event-id: event-id })
      event (map-set events
              { event-id: event-id }
              (merge event { revenue-balance: (+ (get revenue-balance event) organizer-cut) }))
      false
    )
    true
  )
)

(define-private (distribute-resale
  (event-id uint)
  (sale-price uint)
  (royalty-bps uint)
  (seller principal)
)
  (let (
    (platform-cut (calculate-platform-fee sale-price))
    (royalty-cut  (calculate-royalty sale-price royalty-bps))
    (seller-cut   (- sale-price (+ platform-cut royalty-cut)))
  )
    (var-set platform-revenue (+ (var-get platform-revenue) platform-cut))
    (match (map-get? events { event-id: event-id })
      event (map-set events
              { event-id: event-id }
              (merge event { revenue-balance: (+ (get revenue-balance event) royalty-cut) }))
      false
    )
    (as-contract (stx-transfer? seller-cut tx-sender seller))
  )
)

(define-private (mint-ticket
  (event-id uint)
  (buyer principal)
  (price uint)
  (tier (string-ascii 50))
)
  (let (
    (ticket-id (var-get next-ticket-id))
  )
    (map-set tickets
      { ticket-id: ticket-id }
      {
        event-id:        event-id,
        owner:           buyer,
        original-buyer:  buyer,
        purchase-price:  price,
        is-used:         false,
        is-listed:       false,
        tier:            tier
      }
    )
    (var-set next-ticket-id (+ ticket-id u1))
    ticket-id
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS
;; ============================================================

;; --- Event Management ---

(define-public (create-event
  (name         (string-ascii 100))
  (ticket-price uint)
  (total-supply uint)
  (royalty-bps  uint)
  (start-block  uint)
  (end-block    uint)
  (ticket-tier  (string-ascii 50))
)
  (begin
    (asserts! (> (len name) u0)                        ERR-INVALID-INPUT)
    (asserts! (> (len ticket-tier) u0)                 ERR-INVALID-INPUT)
    (asserts! (>= ticket-price MIN-TICKET-PRICE)       ERR-INVALID-PRICE)
    (asserts! (> total-supply u0)                      ERR-INVALID-INPUT)
    (asserts! (<= total-supply MAX-TICKETS-PER-EVENT)  ERR-INVALID-INPUT)
    (asserts! (<= royalty-bps MAX-ROYALTY-BPS)         ERR-INVALID-ROYALTY)
    (asserts! (> end-block start-block)                ERR-INVALID-INPUT)
    (asserts! (>= start-block stacks-block-height)     ERR-INVALID-INPUT)

    (let ((event-id (var-get next-event-id)))
      (map-set events
        { event-id: event-id }
        {
          organizer:       tx-sender,
          name:            name,
          ticket-price:    ticket-price,
          total-supply:    total-supply,
          tickets-sold:    u0,
          royalty-bps:     royalty-bps,
          start-block:     start-block,
          end-block:       end-block,
          is-active:       true,
          is-cancelled:    false,
          revenue-balance: u0,
          ticket-tier:     ticket-tier
        }
      )
      (var-set next-event-id (+ event-id u1))
      (ok event-id)
    )
  )
)

(define-public (cancel-event (event-id uint))
  (begin
    ;; --- bounds check: satisfies analyser for event-id ---
    (asserts! (is-valid-event-id event-id) ERR-INVALID-INPUT)
    (let (
      (event (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    )
      (asserts! (is-eq tx-sender (get organizer event))              ERR-NOT-AUTHORIZED)
      (asserts! (get is-active event)                                ERR-EVENT-NOT-ACTIVE)
      (asserts! (not (get is-cancelled event))                       ERR-EVENT-CANCELLED)
      (asserts! (< stacks-block-height (get start-block event))      ERR-EVENT-ALREADY-STARTED)

      (map-set events
        { event-id: event-id }
        (merge event { is-cancelled: true, is-active: false })
      )
      (ok true)
    )
  )
)

(define-public (update-event-status (event-id uint) (is-active bool))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-event-id event-id) ERR-INVALID-INPUT)
    (let (
      (event (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    )
      (asserts! (is-eq tx-sender (get organizer event)) ERR-NOT-AUTHORIZED)
      (asserts! (not (get is-cancelled event))          ERR-EVENT-CANCELLED)

      (map-set events
        { event-id: event-id }
        (merge event { is-active: is-active })
      )
      (ok true)
    )
  )
)

;; --- Primary Ticket Purchase ---

(define-public (purchase-ticket (event-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-event-id event-id) ERR-INVALID-INPUT)
    (let (
      (event       (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
      (price       (get ticket-price event))
      (buyer-count (get-buyer-ticket-count event-id tx-sender))
    )
      (asserts! (get is-active event)                                  ERR-EVENT-NOT-ACTIVE)
      (asserts! (not (get is-cancelled event))                         ERR-EVENT-CANCELLED)
      (asserts! (>= stacks-block-height (get start-block event))       ERR-EVENT-NOT-ACTIVE)
      (asserts! (<= stacks-block-height (get end-block event))         ERR-EVENT-ENDED)
      (asserts! (< (get tickets-sold event) (get total-supply event))  ERR-EVENT-SOLD-OUT)
      (asserts! (< buyer-count MAX-TICKETS-PER-BUYER)                  ERR-MAX-TICKETS-EXCEEDED)

      (try! (stx-transfer? price tx-sender (as-contract tx-sender)))
      (distribute-primary-sale event-id price)

      (let ((ticket-id (mint-ticket event-id tx-sender price (get ticket-tier event))))
        (map-set events
          { event-id: event-id }
          (merge event { tickets-sold: (+ (get tickets-sold event) u1) })
        )
        (map-set buyer-ticket-count
          { event-id: event-id, buyer: tx-sender }
          { count: (+ buyer-count u1) }
        )
        (ok ticket-id)
      )
    )
  )
)

(define-public (purchase-multiple-tickets (event-id uint) (quantity uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-event-id event-id) ERR-INVALID-INPUT)
    (let (
      (event       (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
      (price       (get ticket-price event))
      (buyer-count (get-buyer-ticket-count event-id tx-sender))
      (total-cost  (* price quantity))
      (new-count   (+ buyer-count quantity))
      (available   (- (get total-supply event) (get tickets-sold event)))
    )
      (asserts! (> quantity u0)                                  ERR-INVALID-INPUT)
      (asserts! (<= quantity u10)                                ERR-INVALID-INPUT)
      (asserts! (get is-active event)                            ERR-EVENT-NOT-ACTIVE)
      (asserts! (not (get is-cancelled event))                   ERR-EVENT-CANCELLED)
      (asserts! (>= stacks-block-height (get start-block event)) ERR-EVENT-NOT-ACTIVE)
      (asserts! (<= stacks-block-height (get end-block event))   ERR-EVENT-ENDED)
      (asserts! (<= quantity available)                          ERR-EVENT-SOLD-OUT)
      (asserts! (<= new-count MAX-TICKETS-PER-BUYER)             ERR-MAX-TICKETS-EXCEEDED)

      (try! (stx-transfer? total-cost tx-sender (as-contract tx-sender)))
      (distribute-primary-sale event-id total-cost)

      (map-set events
        { event-id: event-id }
        (merge event { tickets-sold: (+ (get tickets-sold event) quantity) })
      )
      (map-set buyer-ticket-count
        { event-id: event-id, buyer: tx-sender }
        { count: new-count }
      )

      (let (
        (t1  (if (>= quantity u1)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t2  (if (>= quantity u2)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t3  (if (>= quantity u3)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t4  (if (>= quantity u4)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t5  (if (>= quantity u5)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t6  (if (>= quantity u6)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t7  (if (>= quantity u7)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t8  (if (>= quantity u8)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t9  (if (>= quantity u9)  (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
        (t10 (if (>= quantity u10) (mint-ticket event-id tx-sender price (get ticket-tier event)) u0))
      )
        (ok (list t1 t2 t3 t4 t5 t6 t7 t8 t9 t10))
      )
    )
  )
)

;; --- Resale Marketplace ---

(define-public (list-ticket-for-resale (ticket-id uint) (asking-price uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-ticket-id ticket-id) ERR-INVALID-INPUT)
    (let (
      (ticket    (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR-TICKET-NOT-FOUND))
      (event     (unwrap! (map-get? events  { event-id: (get event-id ticket) }) ERR-EVENT-NOT-FOUND))
      (price-cap (* (get ticket-price event) (/ MAX-RESALE-PRICE-MULTIPLIER u100)))
    )
      (asserts! (is-eq tx-sender (get owner ticket)) ERR-NOT-TICKET-OWNER)
      (asserts! (not (get is-used ticket))           ERR-TICKET-ALREADY-USED)
      (asserts! (not (get is-listed ticket))         ERR-TICKET-ALREADY-LISTED)
      (asserts! (not (get is-cancelled event))       ERR-EVENT-CANCELLED)
      (asserts! (get is-active event)                ERR-EVENT-NOT-ACTIVE)
      (asserts! (<= stacks-block-height (get end-block event)) ERR-EVENT-ENDED)
      (asserts! (>= asking-price MIN-TICKET-PRICE)   ERR-INVALID-PRICE)
      (asserts! (<= asking-price price-cap)          ERR-PRICE-EXCEEDS-CAP)

      (map-set resale-listings
        { ticket-id: ticket-id }
        {
          seller:       tx-sender,
          asking-price: asking-price,
          listed-at:    stacks-block-height
        }
      )
      (map-set tickets
        { ticket-id: ticket-id }
        (merge ticket { is-listed: true })
      )
      (ok true)
    )
  )
)

(define-public (cancel-resale-listing (ticket-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-ticket-id ticket-id) ERR-INVALID-INPUT)
    (let (
      (ticket  (unwrap! (map-get? tickets        { ticket-id: ticket-id }) ERR-TICKET-NOT-FOUND))
      (listing (unwrap! (map-get? resale-listings { ticket-id: ticket-id }) ERR-LISTING-NOT-FOUND))
    )
      (asserts! (is-eq tx-sender (get owner ticket))   ERR-NOT-TICKET-OWNER)
      (asserts! (is-eq tx-sender (get seller listing)) ERR-NOT-AUTHORIZED)

      (map-delete resale-listings { ticket-id: ticket-id })
      (map-set tickets
        { ticket-id: ticket-id }
        (merge ticket { is-listed: false })
      )
      (ok true)
    )
  )
)

(define-public (buy-resale-ticket (ticket-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-ticket-id ticket-id) ERR-INVALID-INPUT)
    (let (
      (listing    (unwrap! (map-get? resale-listings { ticket-id: ticket-id }) ERR-TICKET-NOT-FOR-SALE))
      (ticket     (unwrap! (map-get? tickets         { ticket-id: ticket-id }) ERR-TICKET-NOT-FOUND))
      (event      (unwrap! (map-get? events          { event-id: (get event-id ticket) }) ERR-EVENT-NOT-FOUND))
      (sale-price (get asking-price listing))
      (seller     (get seller listing))
    )
      (asserts! (not (is-eq tx-sender seller))               ERR-SELF-TRANSFER)
      (asserts! (get is-active event)                        ERR-EVENT-NOT-ACTIVE)
      (asserts! (not (get is-cancelled event))               ERR-EVENT-CANCELLED)
      (asserts! (<= stacks-block-height (get end-block event)) ERR-EVENT-ENDED)
      (asserts! (not (get is-used ticket))                   ERR-TICKET-ALREADY-USED)
      (asserts! (get is-listed ticket)                       ERR-TICKET-NOT-FOR-SALE)

      (try! (stx-transfer? sale-price tx-sender (as-contract tx-sender)))
      (try! (distribute-resale
              (get event-id ticket)
              sale-price
              (get royalty-bps event)
              seller
            ))

      (map-delete resale-listings { ticket-id: ticket-id })
      (map-set tickets
        { ticket-id: ticket-id }
        (merge ticket { owner: tx-sender, is-listed: false })
      )
      (ok true)
    )
  )
)

;; --- Ticket Transfer (Gift) ---

(define-public (transfer-ticket (ticket-id uint) (recipient principal))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-ticket-id ticket-id) ERR-INVALID-INPUT)
    (let (
      (ticket (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR-TICKET-NOT-FOUND))
      (event  (unwrap! (map-get? events  { event-id: (get event-id ticket) }) ERR-EVENT-NOT-FOUND))
    )
      (asserts! (is-eq tx-sender (get owner ticket)) ERR-NOT-TICKET-OWNER)
      (asserts! (not (is-eq tx-sender recipient))    ERR-SELF-TRANSFER)
      (asserts! (not (get is-used ticket))           ERR-TICKET-ALREADY-USED)
      (asserts! (not (get is-listed ticket))         ERR-TICKET-ALREADY-LISTED)
      (asserts! (not (get is-cancelled event))       ERR-EVENT-CANCELLED)
      (asserts! (<= stacks-block-height (get end-block event)) ERR-EVENT-ENDED)

      (map-set tickets
        { ticket-id: ticket-id }
        (merge ticket { owner: recipient })
      )
      (ok true)
    )
  )
)

;; --- Ticket Validation / Check-in ---

(define-public (validate-ticket (ticket-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-ticket-id ticket-id) ERR-INVALID-INPUT)
    (let (
      (ticket (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR-TICKET-NOT-FOUND))
      (event  (unwrap! (map-get? events  { event-id: (get event-id ticket) }) ERR-EVENT-NOT-FOUND))
    )
      (asserts! (or (is-eq tx-sender (get organizer event)) (is-contract-owner)) ERR-NOT-AUTHORIZED)
      (asserts! (not (get is-used ticket))     ERR-TICKET-ALREADY-USED)
      (asserts! (not (get is-cancelled event)) ERR-EVENT-CANCELLED)
      (asserts! (>= stacks-block-height (get start-block event)) ERR-EVENT-NOT-ACTIVE)

      (map-set tickets
        { ticket-id: ticket-id }
        (merge ticket { is-used: true })
      )
      (map-set ticket-checkin-log
        { ticket-id: ticket-id }
        { checked-in-at: stacks-block-height, checked-in-by: tx-sender }
      )
      (ok true)
    )
  )
)

;; --- Refund (cancelled events) ---

(define-public (claim-refund (ticket-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-ticket-id ticket-id) ERR-INVALID-INPUT)
    (let (
      (ticket        (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR-TICKET-NOT-FOUND))
      (event         (unwrap! (map-get? events  { event-id: (get event-id ticket) }) ERR-EVENT-NOT-FOUND))
      (refund-amount (get purchase-price ticket))
    )
      (asserts! (is-eq tx-sender (get owner ticket)) ERR-NOT-TICKET-OWNER)
      (asserts! (get is-cancelled event)             ERR-REFUND-NOT-ELIGIBLE)
      (asserts! (not (get is-used ticket))           ERR-TICKET-ALREADY-USED)

      (map-set tickets
        { ticket-id: ticket-id }
        (merge ticket { is-used: true })
      )
      (try! (as-contract (stx-transfer? refund-amount tx-sender (get owner ticket))))
      (ok refund-amount)
    )
  )
)

;; --- Revenue Withdrawal ---

(define-public (withdraw-event-revenue (event-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-event-id event-id) ERR-INVALID-INPUT)
    (let (
      (event   (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
      (balance (get revenue-balance event))
    )
      (asserts! (is-eq tx-sender (get organizer event)) ERR-NOT-AUTHORIZED)
      (asserts! (> balance u0)                          ERR-WITHDRAW-FAILED)

      (map-set events
        { event-id: event-id }
        (merge event { revenue-balance: u0 })
      )
      (try! (as-contract (stx-transfer? balance tx-sender (get organizer event))))
      (ok balance)
    )
  )
)

(define-public (withdraw-platform-revenue)
  (let (
    (balance (var-get platform-revenue))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> balance u0)      ERR-WITHDRAW-FAILED)

    (var-set platform-revenue u0)
    (try! (as-contract (stx-transfer? balance tx-sender CONTRACT-OWNER)))
    (ok balance)
  )
)

;; --- Admin ---

(define-public (admin-cancel-event (event-id uint))
  (begin
    ;; --- bounds check ---
    (asserts! (is-valid-event-id event-id) ERR-INVALID-INPUT)
    (let (
      (event (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    )
      (asserts! (is-contract-owner)            ERR-NOT-AUTHORIZED)
      (asserts! (not (get is-cancelled event)) ERR-EVENT-CANCELLED)

      (map-set events
        { event-id: event-id }
        (merge event { is-cancelled: true, is-active: false })
      )
      (ok true)
    )
  )
)
