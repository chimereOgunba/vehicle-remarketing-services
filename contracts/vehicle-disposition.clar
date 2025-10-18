;; Vehicle Disposition Platform
;; Smart contract for managing vehicle remarketing operations

;; Error constants
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_VEHICLE_NOT_FOUND (err u101))
(define-constant ERR_INVALID_STATUS (err u102))
(define-constant ERR_AUCTION_ACTIVE (err u103))
(define-constant ERR_BID_TOO_LOW (err u104))

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var vehicle-id-counter uint u0)

;; Vehicle status enum
(define-constant STATUS_INTAKE u1)
(define-constant STATUS_VALUATION u2)
(define-constant STATUS_AUCTION u3)
(define-constant STATUS_SOLD u4)
(define-constant STATUS_DISPOSED u5)

;; Data maps
(define-map vehicles
  uint
  {
    vin: (string-ascii 17),
    make: (string-ascii 20),
    model: (string-ascii 30),
    year: uint,
    mileage: uint,
    condition: (string-ascii 20),
    status: uint,
    valuation: uint,
    owner: principal,
    created-at: uint
  }
)

(define-map vehicle-auctions
  uint
  {
    vehicle-id: uint,
    starting-price: uint,
    current-bid: uint,
    highest-bidder: (optional principal),
    auction-end: uint,
    active: bool
  }
)

(define-map user-bids
  { vehicle-id: uint, bidder: principal }
  { amount: uint, timestamp: uint }
)

;; Authorization check
(define-private (is-authorized (caller principal))
  (or (is-eq caller (var-get contract-owner))
      (is-some (map-get? vehicles u1))))

;; Register a new vehicle for remarketing
(define-public (register-vehicle (vin (string-ascii 17)) (make (string-ascii 20)) (model (string-ascii 30)) (year uint) (mileage uint) (condition (string-ascii 20)))
  (let ((vehicle-id (+ (var-get vehicle-id-counter) u1)))
    (map-set vehicles vehicle-id {
      vin: vin,
      make: make,
      model: model,
      year: year,
      mileage: mileage,
      condition: condition,
      status: STATUS_INTAKE,
      valuation: u0,
      owner: tx-sender,
      created-at: stacks-block-height
    })
    (var-set vehicle-id-counter vehicle-id)
    (ok vehicle-id)))

;; Update vehicle valuation
(define-public (update-valuation (vehicle-id uint) (valuation uint))
  (match (map-get? vehicles vehicle-id)
    vehicle-data
    (if (is-eq tx-sender (var-get contract-owner))
      (begin
        (map-set vehicles vehicle-id (merge vehicle-data {
          valuation: valuation,
          status: STATUS_VALUATION
        }))
        (ok true))
      ERR_NOT_AUTHORIZED)
    ERR_VEHICLE_NOT_FOUND))

;; Create auction for vehicle
(define-public (create-auction (vehicle-id uint) (starting-price uint) (duration uint))
  (match (map-get? vehicles vehicle-id)
    vehicle-data
    (if (and (is-eq tx-sender (get owner vehicle-data))
             (is-eq (get status vehicle-data) STATUS_VALUATION))
      (begin
        (map-set vehicles vehicle-id (merge vehicle-data { status: STATUS_AUCTION }))
        (map-set vehicle-auctions vehicle-id {
          vehicle-id: vehicle-id,
          starting-price: starting-price,
          current-bid: starting-price,
          highest-bidder: none,
          auction-end: (+ stacks-block-height duration),
          active: true
        })
        (ok true))
      ERR_NOT_AUTHORIZED)
    ERR_VEHICLE_NOT_FOUND))

;; Place bid on vehicle
(define-public (place-bid (vehicle-id uint) (bid-amount uint))
  (match (map-get? vehicle-auctions vehicle-id)
    auction-data
    (if (and (get active auction-data)
             (< stacks-block-height (get auction-end auction-data))
             (> bid-amount (get current-bid auction-data)))
      (begin
        (map-set vehicle-auctions vehicle-id (merge auction-data {
          current-bid: bid-amount,
          highest-bidder: (some tx-sender)
        }))
        (map-set user-bids { vehicle-id: vehicle-id, bidder: tx-sender } {
          amount: bid-amount,
          timestamp: stacks-block-height
        })
        (ok true))
      ERR_BID_TOO_LOW)
    ERR_VEHICLE_NOT_FOUND))

;; Finalize auction
(define-public (finalize-auction (vehicle-id uint))
  (match (map-get? vehicle-auctions vehicle-id)
    auction-data
    (if (and (get active auction-data)
             (>= stacks-block-height (get auction-end auction-data)))
      (begin
        (map-set vehicle-auctions vehicle-id (merge auction-data { active: false }))
        (match (get highest-bidder auction-data)
          winner
          (match (map-get? vehicles vehicle-id)
            vehicle-data
            (begin
              (map-set vehicles vehicle-id (merge vehicle-data { status: STATUS_SOLD }))
              (ok (some winner)))
            ERR_VEHICLE_NOT_FOUND)
          (ok none)))
      ERR_AUCTION_ACTIVE)
    ERR_VEHICLE_NOT_FOUND))

;; Read-only functions
(define-read-only (get-vehicle (vehicle-id uint))
  (map-get? vehicles vehicle-id))

(define-read-only (get-auction (vehicle-id uint))
  (map-get? vehicle-auctions vehicle-id))

(define-read-only (get-vehicle-count)
  (var-get vehicle-id-counter))

(define-read-only (get-user-bid (vehicle-id uint) (bidder principal))
  (map-get? user-bids { vehicle-id: vehicle-id, bidder: bidder }))

